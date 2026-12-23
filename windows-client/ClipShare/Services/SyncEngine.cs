using System.Collections.Concurrent;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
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
    private readonly ConcurrentDictionary<string, ClientWebSocket> _outboundSockets = new();
    private readonly ConcurrentDictionary<string, NetworkStream> _inboundSockets = new();

    private MulticastService? _mdnsService;
    private ServiceDiscovery? _serviceDiscovery;
    private ServiceProfile? _serviceProfile;
    private TcpListener? _tcpListener;
    private CancellationTokenSource? _cts;
    private volatile bool _running;
    private bool _disposed;
    private int _listenPort;

    /// <summary>
    /// Провайдер истории для ответов на historyRequest.
    /// Устанавливается из AppState (возвращает актуальную историю).
    /// </summary>
    public Func<List<ClipEntry>>? HistoryProvider { get; set; }

    /// <summary>Порт, на котором слушает WebSocket-сервер этого устройства (0 если не запущен).</summary>
    public int ListenPort => _listenPort;

    /// <summary>Локальный адрес этого устройства для ручного подключения (host:port).</summary>
    public string LocalAddress => _listenPort > 0 ? $"{GetLocalIPAddress()}:{_listenPort}" : "сервер не запущен";

    public SyncEngine(SettingsStore settings)
    {
        _settings = settings;
    }

    /// <summary>
    /// Получить локальный IP-адрес этой машины (первый не-loopback IPv4).
    /// </summary>
    private static string GetLocalIPAddress()
    {
        try
        {
            foreach (var ip in Dns.GetHostAddresses(Dns.GetHostName()))
            {
                if (ip.AddressFamily == AddressFamily.InterNetwork && !IPAddress.IsLoopback(ip))
                    return ip.ToString();
            }
        }
        catch
        {
            // Сеть недоступна
        }
        return "127.0.0.1";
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
            StartMdns();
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

        // Закрыть все исходящие соединения
        foreach (var ws in _outboundSockets.Values)
        {
            try { ws.Dispose(); } catch { }
        }
        _outboundSockets.Clear();

        // Закрыть все входящие соединения
        foreach (var ws in _inboundSockets.Values)
        {
            try { ws.Dispose(); } catch { }
        }
        _inboundSockets.Clear();

        // Остановить mDNS
        try
        {
            _serviceDiscovery?.Unadvertise();
            _serviceDiscovery?.Dispose();
        }
        catch { }
        _serviceDiscovery = null;
        _serviceProfile = null;

        try { _mdnsService?.Stop(); } catch { }
        _mdnsService = null;

        // Остановить TCP-сервер
        try { _tcpListener?.Stop(); } catch { }
        _tcpListener = null;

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

        await SendToAllAsync(bytes);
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

        await SendToAllAsync(bytes);
    }

    private async Task SendToAllAsync(byte[] bytes)
    {
        var token = _cts?.Token ?? default;

        // Исходящие соединения (ClientWebSocket)
        foreach (var ws in _outboundSockets.Values)
        {
            if (ws.State == WebSocketState.Open)
            {
                try
                {
                    await ws.SendAsync(new ArraySegment<byte>(bytes), WebSocketMessageType.Text, true, token);
                }
                catch
                {
                    // Соединение разорвано — проигнорируем
                }
            }
        }

        // Входящие соединения (NetworkStream) — отправляем WS frame вручную
        foreach (var kvp in _inboundSockets)
        {
            try
            {
                await WriteWebSocketFrameAsync(kvp.Value, bytes, token);
            }
            catch
            {
                // Соединение разорвано — удалите из словаря
                _inboundSockets.TryRemove(kvp.Key, out _);
            }
        }
    }

    /// <summary>
    /// Записать один текстовый WS-кадр (без маскировки, сервер->клиент) в поток.
    /// </summary>
    private static async Task WriteWebSocketFrameAsync(NetworkStream stream, byte[] payload, CancellationToken token)
    {
        // Заголовок кадра: FIN + text opcode (0x81), затем длина (без mask b
        byte[] header;
        if (payload.Length < 126)
        {
            header = new byte[] { 0x81, (byte)payload.Length };
        }
        else if (payload.Length <= ushort.MaxValue)
        {
            header = new byte[] { 0x81, 126, (byte)(payload.Length >> 8), (byte)(payload.Length & 0xFF) };
        }
        else
        {
            header = new byte[10];
            header[0] = 0x81;
            header[1] = 127;
            long len = payload.Length;
            for (int i = 0; i < 8; i++)
            {
                header[9 - i] = (byte)(len & 0xFF);
                len >>= 8;
            }
        }

        await stream.WriteAsync(header, token);
        await stream.WriteAsync(payload, token);
    }

    // MARK: - WebSocket Server (TCP + ручной WS handshake)

    private void StartWebSocketServer()
    {
        try
        {
            _tcpListener = new TcpListener(IPAddress.Any, 0);
            _tcpListener.Start();
            _listenPort = ((IPEndPoint)_tcpListener!.LocalEndpoint!).Port;

            _ = Task.Run(AcceptTcpConnectionsAsync);
        }
        catch (Exception ex)
        {
            OnError?.Invoke($"Не удалось запустить WebSocket сервер: {ex.Message}");
        }
    }

    private async Task AcceptTcpConnectionsAsync()
    {
        var token = _cts?.Token ?? default;

        while (_running && !token.IsCancellationRequested)
        {
            try
            {
                var tcpClient = await _tcpListener!.AcceptTcpClientAsync(token);
                _ = Task.Run(() => HandleTcpConnectionAsync(tcpClient, token), token);
            }
            catch (OperationCanceledException)
            {
                break;
            }
            catch (Exception)
            {
                if (!_running) break;
                // Временная ошибка — продолжаем
                await Task.Delay(100, token);
            }
        }
    }

    private async Task HandleTcpConnectionAsync(TcpClient tcpClient, CancellationToken token)
    {
        var streamKey = tcpClient.Client.RemoteEndPoint?.ToString() ?? Guid.NewGuid().ToString();
        NetworkStream? registeredStream = null;

        try
        {
            tcpClient.NoDelay = true;
            var stream = tcpClient.GetStream();

            // WebSocket handshake (RFC 6455)
            var handshakeOk = await PerformWebSocketHandshakeAsync(stream, token);
            if (!handshakeOk)
            {
                tcpClient.Close();
                return;
            }

            // Зарегистрировать входящее соединение для рассылки
            registeredStream = stream;
            _inboundSockets[streamKey] = stream;

            await ReceiveRawWebSocketMessagesAsync(stream, token);
        }
        catch (OperationCanceledException)
        {
            // Отмена — нормально
        }
        catch (Exception)
        {
            if (_running)
            {
                // Ошибка соединения — логируем но не падаем
            }
        }
        finally
        {
            if (registeredStream != null)
            {
                _inboundSockets.TryRemove(streamKey, out _);
            }
            try { tcpClient.Close(); } catch { }
        }
    }

    private async Task<bool> PerformWebSocketHandshakeAsync(NetworkStream stream, CancellationToken token)
    {
        try
        {
            var buffer = new byte[4096];
            var builder = new StringBuilder();
            int bytesRead;

            // Читаем HTTP upgrade request
            while ((bytesRead = await stream.ReadAsync(buffer, token)) > 0)
            {
                builder.Append(Encoding.UTF8.GetString(buffer, 0, bytesRead));
                if (builder.ToString().Contains("\r\n\r\n"))
                    break;
            }

            var request = builder.ToString();
            if (!request.Contains("Upgrade: websocket", StringComparison.OrdinalIgnoreCase))
                return false;

            // Извлекаем Sec-WebSocket-Key
            var keyLine = request.Split('\n')
                .FirstOrDefault(l => l.TrimStart().StartsWith("Sec-WebSocket-Key:", StringComparison.OrdinalIgnoreCase));

            if (keyLine == null)
                return false;

            var key = keyLine.Split(':')[1].Trim();
            var acceptKey = ComputeWebSocketAccept(key);

            // Отправляем 101 Switching Protocols
            var response = $"HTTP/1.1 101 Switching Protocols\r\n" +
                           $"Upgrade: websocket\r\n" +
                           $"Connection: Upgrade\r\n" +
                           $"Sec-WebSocket-Accept: {acceptKey}\r\n" +
                           "\r\n";

            var responseBytes = Encoding.UTF8.GetBytes(response);
            await stream.WriteAsync(responseBytes, token);
            return true;
        }
        catch
        {
            return false;
        }
    }

    private static string ComputeWebSocketAccept(string key)
    {
        var combined = key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11";
        using var sha1 = System.Security.Cryptography.SHA1.Create();
        var hash = sha1.ComputeHash(Encoding.UTF8.GetBytes(combined));
        return Convert.ToBase64String(hash);
    }

    private async Task ReceiveRawWebSocketMessagesAsync(NetworkStream stream, CancellationToken token)
    {
        var buffer = new byte[8192];
        var messageBuilder = new StringBuilder();
        var frameBuffer = new List<byte>();

        try
        {
            while (_running && !token.IsCancellationRequested)
            {
                var bytesRead = await stream.ReadAsync(buffer, token);
                if (bytesRead == 0) break;

                // Добавляем прочитанные байты в буфер кадров
                frameBuffer.AddRange(buffer.AsSpan(0, bytesRead).ToArray());

                // Пытаемся извлечьcomplete кадры
                while (frameBuffer.Count >= 2)
                {
                    var firstByte = frameBuffer[0];
                    var secondByte = frameBuffer[1];

                    var fin = (firstByte & 0x80) != 0;
                    var opcode = firstByte & 0x0F;
                    var isMasked = (secondByte & 0x80) != 0;
                    var payloadLen = secondByte & 0x7F;

                    int headerLen = 2;
                    long actualPayloadLen = payloadLen;

                    // Extended payload length
                    if (payloadLen == 126)
                    {
                        if (frameBuffer.Count < 4) break; // ждём больше данных
                        actualPayloadLen = (frameBuffer[2] << 8) | frameBuffer[3];
                        headerLen = 4;
                    }
                    else if (payloadLen == 127)
                    {
                        if (frameBuffer.Count < 10) break; // ждём больше данных
                        actualPayloadLen = 0;
                        for (int i = 0; i < 8; i++)
                            actualPayloadLen = (actualPayloadLen << 8) | frameBuffer[2 + i];
                        headerLen = 10;
                    }

                    // Masking key (4 байта после заголовка)
                    int maskKeyOffset = headerLen;
                    int payloadOffset = headerLen + (isMasked ? 4 : 0);
                    int totalFrameLen = payloadOffset + (int)actualPayloadLen;

                    // Ждём полный кадр
                    if (frameBuffer.Count < totalFrameLen) break;

                    // Извлекаем mask key если есть
                    byte[]? maskKey = null;
                    if (isMasked)
                    {
                        maskKey = new byte[4];
                        Array.Copy(frameBuffer.ToArray(), maskKeyOffset, maskKey, 0, 4);
                    }

                    // Извлекаем payload
                    var payload = new byte[actualPayloadLen];
                    Array.Copy(frameBuffer.ToArray(), payloadOffset, payload, 0, (int)actualPayloadLen);

                    // Декодируем если замаскирован
                    if (maskKey != null)
                    {
                        for (int i = 0; i < payload.Length; i++)
                            payload[i] ^= maskKey[i % 4];
                    }

                    // Удалим обработанный кадр из буфера
                    frameBuffer.RemoveRange(0, totalFrameLen);

                    // Обрабатываем opcode
                    if (opcode == 0x8) // Close
                    {
                        return;
                    }
                    else if (opcode == 0x9) // Ping
                    {
                        // Respond with pong (упрощённо - игнорируем)
                        continue;
                    }
                    else if (opcode == 0x1) // Text
                    {
                        messageBuilder.Append(Encoding.UTF8.GetString(payload));

                        // Предполагаем, что сообщение completo в этом frame (FIN=1)
                        if (fin)
                        {
                            var message = messageBuilder.ToString();
                            messageBuilder.Clear();
                            // Reply-колбэк: отправить ответ через то же входящее соединение.
                            ProcessMessage(message, json =>
                            {
                                var bytes = Encoding.UTF8.GetBytes(json);
                                return WriteWebSocketFrameAsync(stream, bytes, token);
                            });
                        }
                    }
                }
            }
        }
        catch (OperationCanceledException)
        {
            // Отмена — нормально
        }
        catch
        {
            // Соединение закрыто
        }
    }

    private void ProcessMessage(string rawMessage, Func<string, Task>? replyAsync = null)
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
                    // Пир запросил историю — отправляем свою.
                    SendHistoryResponse(replyAsync);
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

    /// <summary>
    /// Сформировать и отправить historyResponse с нашей историей.
    /// </summary>
    private void SendHistoryResponse(Func<string, Task>? replyAsync)
    {
        if (replyAsync == null || HistoryProvider == null) return;

        var entries = HistoryProvider();
        var response = new SyncMessage
        {
            Type = "historyResponse",
            DeviceId = _settings.DeviceId,
            DeviceName = _settings.DeviceName,
            Entries = entries
        };

        var json = JsonSerializer.Serialize(response);
        _ = replyAsync(json);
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

    private void StartMdns()
    {
        try
        {
            _mdnsService = new MulticastService();
            _mdnsService.Start();

            _serviceDiscovery = new ServiceDiscovery(_mdnsService);

            // Реклама нашего сервиса
            if (_listenPort > 0)
            {
                _serviceProfile = new ServiceProfile($"ClipShare-{_settings.DeviceId}", "_clipshare._tcp", (ushort)_listenPort);
                _serviceProfile.AddProperty("deviceId", _settings.DeviceId);
                _serviceProfile.AddProperty("deviceName", _settings.DeviceName);
                _serviceProfile.AddProperty("port", _listenPort.ToString());

                _serviceDiscovery.Advertise(_serviceProfile);
            }

            // Обнаружение других устройств
            _serviceDiscovery.ServiceInstanceDiscovered += (sender, args) =>
            {
                try
                {
                    var instanceName = args.ServiceInstanceName.ToString();
                    
                    // Пропускаем себя
                    if (instanceName.Contains(_settings.DeviceId))
                        return;

                    // Извлекаем host:port из SRV-записей в сообщении
                    var srvRecords = args.Message.AdditionalRecords
                        .OfType<Makaretu.Dns.SRVRecord>()
                        .Where(r => r.Name == args.ServiceInstanceName)
                        .ToList();

                    if (srvRecords.Count == 0)
                        return;

                    var srv = srvRecords[0];
                    var target = srv.Target.ToString();
                    var port = (int)srv.Port;

                    // Пытаемся разрешить target в IP через A-записи
                    string host = target;
                    var aRecords = args.Message.AdditionalRecords
                        .OfType<Makaretu.Dns.ARecord>()
                        .Where(r => r.Name == srv.Target)
                        .ToList();

                    if (aRecords.Count > 0)
                    {
                        host = aRecords[0].Address.ToString();
                    }

                    var peer = new PeerInfo
                    {
                        DeviceId = srv.Name.ToString().Split('.')[0].Replace("ClipShare-", ""),
                        DisplayName = srv.Name.ToString().Split('.')[0],
                        Host = host,
                        Port = port
                    };

                    AddPeer(peer);

                    // Автоподключение к обнаруженному устройству
                    _ = Task.Run(async () =>
                    {
                        try
                        {
                            await ConnectWithRetryAsync(peer, maxRetries: 3);
                        }
                        catch
                        {
                            // Не удалось подключиться — пиры будут обнаружены повторно
                        }
                    });
                }
                catch
                {
                    // Ошибка обработки — игнорируем
                }
            };
        }
        catch (Exception ex)
        {
            OnError?.Invoke($"mDNS error: {ex.Message}");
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
        await ConnectWithRetryAsync(peer);
    }

    private async Task ConnectWithRetryAsync(PeerInfo peer, int maxRetries = 5)
    {
        for (int attempt = 0; attempt < maxRetries && _running; attempt++)
        {
            try
            {
                await ConnectToPeerAsync(peer);
                return; // Успех
            }
            catch
            {
                if (attempt < maxRetries - 1)
                {
                    // Экспоненциальная backoff-задержка
                    var delay = TimeSpan.FromSeconds(Math.Min(30, Math.Pow(2, attempt)));
                    await Task.Delay(delay);
                }
            }
        }
    }

    private async Task ConnectToPeerAsync(PeerInfo peer)
    {
        if (_outboundSockets.ContainsKey(peer.DeviceId))
            return;

        var ws = new ClientWebSocket();
        var uri = new Uri($"ws://{peer.Host}:{peer.Port}/sync");

        await ws.ConnectAsync(uri, _cts?.Token ?? default);
        _outboundSockets[peer.DeviceId] = ws;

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
        _ = ReceiveWebSocketMessagesAsync(ws);
    }

    private async Task ReceiveWebSocketMessagesAsync(ClientWebSocket ws)
    {
        var buffer = new byte[8192];
        var messageBuilder = new StringBuilder();

        try
        {
            while (_running && ws.State == WebSocketState.Open)
            {
                var result = await ws.ReceiveAsync(new ArraySegment<byte>(buffer), _cts?.Token ?? default);

                if (result.MessageType == WebSocketMessageType.Close)
                    break;

                messageBuilder.Append(Encoding.UTF8.GetString(buffer, 0, result.Count));

                if (result.EndOfMessage)
                {
                    var message = messageBuilder.ToString();
                    messageBuilder.Clear();

                    // Reply-колбэк: отправить ответ через то же исходящее соединение.
                    ProcessMessage(message, json =>
                    {
                        var bytes = Encoding.UTF8.GetBytes(json);
                        return ws.SendAsync(new ArraySegment<byte>(bytes), WebSocketMessageType.Text, true, _cts?.Token ?? default);
                    });
                }
            }
        }
        catch (WebSocketException)
        {
            // Соединение закрыто — нормально
        }
        catch (OperationCanceledException)
        {
            // Отмена — нормально
        }
        finally
        {
            _outboundSockets.TryRemove(GetDeviceIdFromSocket(ws), out _);
        }
    }

    private string GetDeviceIdFromSocket(ClientWebSocket ws)
    {
        // Найти DeviceId по socket
        foreach (var kvp in _outboundSockets)
        {
            if (kvp.Value == ws)
                return kvp.Key;
        }
        return string.Empty;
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