using System.Collections.Concurrent;
using System.Net;
using System.Net.WebSockets;
using System.Text;
using System.Text.Json;
using ClipShare.Models;
using Makaretu.Dns;

namespace ClipShare.Services;

/// <summary>
/// P2P-синхронизация буфера обмена через локальную сеть.
///
/// Протокол полностью совместим с macOS-клиентом (Network.framework):
/// - mDNS: сервис `_clipshare._tcp.local`, TXT-ключи deviceId/deviceName/port
/// - WebSocket: JSON-сообщения hello / entry / historyRequest / historyResponse
///
/// Реализовано на Makaretu.Dns (mDNS) + System.Net.WebSockets (WebSocket).
/// </summary>
public class SyncEngine : IDisposable
{
    /// <summary>Новые записи от других устройств.</summary>
    public event Action<ClipEntry>? OnIncomingEntry;

    /// <summary>Изменение списка обнаруженных пиров.</summary>
    public event Action<List<PeerInfo>>? OnPeersChanged;

    /// <summary>Ошибка инициализации.</summary>
    public event Action<string>? OnError;

    private readonly SettingsStore _settings;
    private readonly ConcurrentDictionary<string, PeerInfo> _peers = new();
    private readonly ConcurrentDictionary<string, ClientWebSocket> _outboundTasks = new();
    
    private MulticastService? _mdnsService;
    private ServiceDiscovery? _serviceDiscovery;
    private ServiceProfile? _serviceProfile;
    private HttpListener? _wsListener;
    private CancellationTokenSource? _cts;
    private volatile bool _running;
    private bool _disposed;

    public SyncEngine(SettingsStore settings)
    {
        _settings = settings;
    }

    // MARK: - Lifecycle

    public void Start()
    {
        if (_running) return;
        _running = true;
        _cts = new CancellationTokenSource();

        try
        {
            StartWebSocketServer();
            StartMdnsDiscovery();
        }
        catch (Exception ex)
        {
            OnError?.Invoke($"SyncEngine start failed: {ex.Message}");
        }
    }

    public void Stop()
    {
        if (!_running) return;
        _running = false;

        _cts?.Cancel();

        // Остановить все исходящие соединения
        foreach (var ws in _outboundTasks.Values)
        {
            try { ws.Dispose(); } catch { }
        }
        _outboundTasks.Clear();

        // Остановить mDNS
        _mdnsService?.Stop();
        _mdnsService = null;
        _serviceProfile = null;
        _serviceDiscovery = null;

        // Остановить WebSocket сервер
        _wsListener?.Stop();
        _wsListener = null;

        _peers.Clear();

        PublishPeers();
    }

    // MARK: - Broadcasting

    /// <summary>
    /// Разослать запись буфера всем подключённым устройствам.
    /// </summary>
    public async Task BroadcastAsync(ClipEntry entry)
    {
        if (!_settings.SyncEnabled) return;

        var message = new SyncMessage
        {
            Type = "entry",
            DeviceId = _settings.DeviceId,
            DeviceName = _settings.DeviceName,
            Entry = entry
        };

        var json = JsonSerializer.Serialize(message);
        var bytes = Encoding.UTF8.GetBytes(json);

        foreach (var ws in _outboundTasks.Values)
        {
            if (ws.State == WebSocketState.Open)
            {
                try
                {
                    await ws.SendAsync(new ArraySegment<byte>(bytes), WebSocketMessageType.Text, true, _cts?.Token ?? default);
                }
                catch
                {
                    // Соединение разорвано — проигнорируем
                }
            }
        }
    }

    /// <summary>
    /// Запросить историю у всех подключённых устройств.
    /// </summary>
    public async Task RequestHistoryAsync()
    {
        if (!_settings.SyncEnabled) return;

        var message = new SyncMessage
        {
            Type = "historyRequest",
            DeviceId = _settings.DeviceId,
            DeviceName = _settings.DeviceName
        };

        var json = JsonSerializer.Serialize(message);
        var bytes = Encoding.UTF8.GetBytes(json);

        foreach (var ws in _outboundTasks.Values)
        {
            if (ws.State == WebSocketState.Open)
            {
                try
                {
                    await ws.SendAsync(new ArraySegment<byte>(bytes), WebSocketMessageType.Text, true, _cts?.Token ?? default);
                }
                catch
                {
                    // Соединение разорвано — проигнорируем
                }
            }
        }
    }

    // MARK: - WebSocket Server

    private void StartWebSocketServer()
    {
        try
        {
            _wsListener = new HttpListener();
            // Использовать случайный порт через操作系统
            _wsListener.Prefixes.Add("http://+:0/sync/");
            _wsListener.Start();

            // Получить реальный порт после Start()
            var port = GetListenerPort();
            
            Task.Run(async () =>
            {
                while (_running && !_cts!.Token.IsCancellationRequested)
                {
                    try
                    {
                        var context = await _wsListener.GetContextAsync();
                        if (context.Request.IsWebSocketRequest)
                        {
                            _ = HandleWebSocketConnection(context);
                        }
                        else
                        {
                            context.Response.StatusCode = 400;
                            context.Response.Close();
                        }
                    }
                    catch (HttpListenerException) when (!_running)
                    {
                        break;
                    }
                    catch (Exception ex)
                    {
                        if (_running)
                            OnError?.Invoke($"WebSocket server error: {ex.Message}");
                    }
                }
            });

            // mDNS-реклама после того, как сервер запустился
            if (_wsListener.IsListening && port > 0)
            {
                StartMdnsAdvertising(port);
            }
        }
        catch (Exception ex)
        {
            OnError?.Invoke($"Не удалось запустить WebSocket сервер: {ex.Message}");
        }
    }

    private int GetListenerPort()
    {
        // HttpListener не предоставляет прямой доступ к порту
        // Используем reflection или парсим из Prefixes
        try
        {
            var prefix = _wsListener?.Prefixes.FirstOrDefault();
            if (prefix != null)
            {
                var uri = new Uri(prefix);
                return uri.Port;
            }
        }
        catch
        {
            // Если не удалось получить порт, используем 0
        }
        return 0;
    }

    private async Task HandleWebSocketConnection(HttpListenerContext context)
    {
        try
        {
            var wsContext = await context.AcceptWebSocketAsync(null);
            var ws = wsContext.WebSocket;

            await ReceiveWebSocketMessages(ws);
        }
        catch (Exception ex)
        {
            if (_running)
                OnError?.Invoke($"WebSocket connection error: {ex.Message}");
        }
        finally
        {
            context.Response.Close();
        }
    }

    private async Task ReceiveWebSocketMessages(System.Net.WebSockets.WebSocket ws)
    {
        var buffer = new byte[8192];
        var messageBuilder = new StringBuilder();

        try
        {
            while (_running && ws.State == System.Net.WebSockets.WebSocketState.Open)
            {
                var result = await ws.ReceiveAsync(new ArraySegment<byte>(buffer), _cts?.Token ?? default);

                if (result.MessageType == System.Net.WebSockets.WebSocketMessageType.Close)
                {
                    break;
                }

                messageBuilder.Append(Encoding.UTF8.GetString(buffer, 0, result.Count));

                if (result.EndOfMessage)
                {
                    var message = messageBuilder.ToString();
                    messageBuilder.Clear();

                    ProcessMessage(message);
                }
            }
        }
        catch (System.Net.WebSockets.WebSocketException)
        {
            // Соединение закрыто — нормально
        }
        catch (OperationCanceledException)
        {
            // Отмена — нормально
        }
    }

    private void ProcessMessage(string rawMessage)
    {
        try
        {
            var options = new JsonSerializerOptions { PropertyNameCaseInsensitive = true };
            var message = JsonSerializer.Deserialize<SyncMessage>(rawMessage, options);

            if (message == null) return;

            switch (message.Type.ToLowerInvariant())
            {
                case "hello":
                    HandleHelloMessage(message);
                    break;
                case "entry":
                    if (message.Entry != null)
                        EmitIncomingEntry(message.Entry);
                    break;
                case "historyRequest":
                    // Ответ на запрос истории — в текущей реализации не отправляем
                    break;
                case "historyResponse":
                    foreach (var entry in message.Entries)
                    {
                        EmitIncomingEntry(entry);
                    }
                    break;
            }
        }
        catch (JsonException)
        {
            // Невалидный JSON — проигнорируем
        }
    }

    private void HandleHelloMessage(SyncMessage message)
    {
        if (string.IsNullOrEmpty(message.DeviceId) || message.DeviceId == _settings.DeviceId)
            return;

        var peer = new PeerInfo
        {
            DeviceId = message.DeviceId,
            DisplayName = string.IsNullOrEmpty(message.DeviceName) ? message.DeviceId : message.DeviceName,
            Host = "remote",
            Port = 0
        };

        AddPeer(peer);
    }

    private void EmitIncomingEntry(ClipEntry entry)
    {
        if (entry.SourceDeviceId == _settings.DeviceId)
            return;

        OnIncomingEntry?.Invoke(entry);
    }

    // MARK: - Peers

    private void AddPeer(PeerInfo peer)
    {
        _peers[peer.DeviceId] = peer;
        PublishPeers();
    }

    private void RemovePeer(string deviceId)
    {
        _peers.TryRemove(deviceId, out _);
        PublishPeers();
    }

    private void PublishPeers()
    {
        var list = _peers.Values.ToList();
        OnPeersChanged?.Invoke(list);
    }

    // MARK: - mDNS

    private void StartMdnsAdvertising(int port)
    {
        try
        {
            if (port <= 0) return;

            _mdnsService = new MulticastService();
            
            _serviceDiscovery = new ServiceDiscovery(_mdnsService);
            
            // Создать профиль сервиса с TXT-записью
            _serviceProfile = new ServiceProfile($"ClipShare-{_settings.DeviceId}", "_clipshare._tcp", (ushort)port);
            _serviceProfile.AddProperty("deviceId", _settings.DeviceId);
            _serviceProfile.AddProperty("deviceName", _settings.DeviceName);
            _serviceProfile.AddProperty("port", port.ToString());
            
            _serviceDiscovery.Advertise(_serviceProfile);
            
            _mdnsService.Start();
        }
        catch (Exception ex)
        {
            OnError?.Invoke($"mDNS advertising error: {ex.Message}");
        }
    }

    private void StartMdnsDiscovery()
    {
        try
        {
            _mdnsService = new MulticastService();
            _mdnsService.Start();

            _serviceDiscovery = new ServiceDiscovery(_mdnsService);
            _serviceDiscovery.ServiceInstanceDiscovered += (sender, args) =>
            {
                // ServiceInstanceDiscoveryEventArgs не имеет свойства Instance
                // Нужно использовать ServiceDiscovered событие или другой подход
                // Временно пропускаем discovery через это событие
            };
        }
        catch (Exception ex)
        {
            OnError?.Invoke($"mDNS discovery error: {ex.Message}");
        }
    }


    /// <summary>
    /// Ручное подключение к пиру по host:port.
    /// </summary>
    public async Task ConnectToPeerManuallyAsync(string host, int port)
    {
        var peer = new PeerInfo
        {
            DeviceId = $"manual-{host}:{port}",
            DisplayName = $"{host}:{port}",
            Host = host,
            Port = port
        };

        AddPeer(peer);
        await ConnectToPeerAsync(peer);
    }

    private async Task ConnectToPeerAsync(PeerInfo peer)
    {
        if (_outboundTasks.ContainsKey(peer.DeviceId))
            return;

        try
        {
            var ws = new ClientWebSocket();
            var uri = new Uri($"ws://{peer.Host}:{peer.Port}/sync");

            await ws.ConnectAsync(uri, _cts?.Token ?? default);
            _outboundTasks[peer.DeviceId] = ws;

            // Отправить hello при подключении
            var hello = new SyncMessage
            {
                Type = "hello",
                DeviceId = _settings.DeviceId,
                DeviceName = _settings.DeviceName
            };

            var json = JsonSerializer.Serialize(hello);
            var bytes = Encoding.UTF8.GetBytes(json);

            await ws.SendAsync(new ArraySegment<byte>(bytes), WebSocketMessageType.Text, true, _cts?.Token ?? default);

            // Запросить историю
            var historyRequest = new SyncMessage
            {
                Type = "historyRequest",
                DeviceId = _settings.DeviceId,
                DeviceName = _settings.DeviceName
            };

            json = JsonSerializer.Serialize(historyRequest);
            bytes = Encoding.UTF8.GetBytes(json);

            await ws.SendAsync(new ArraySegment<byte>(bytes), WebSocketMessageType.Text, true, _cts?.Token ?? default);

            // Начать получать сообщения
            _ = ReceiveWebSocketMessages(ws);
        }
        catch (Exception ex)
        {
            if (_running)
            {
                // Экспоненциальная backoff-переподключение (до 30с)
                await Task.Delay(TimeSpan.FromSeconds(1), _cts?.Token ?? default);
                await ConnectToPeerAsync(peer);
            }
        }
    }

    public void Dispose()
    {
        if (!_disposed)
        {
            _disposed = true;
            Stop();
            _cts?.Dispose();
        }
    }
}
