using System.Collections.Concurrent;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Text;
using System.Text.Json;
using ClipShare.Models;

namespace ClipShare.Services;

/// <summary>
/// P2P-синхронизация буфера обмена через локальную сеть.
///
/// Протокол (одинаковый на Windows и macOS, порт по умолчанию 8765):
/// - UDP broadcast-обнаружение: периодические JSON-датаграммы
///   {"type":"discover"|"hello", deviceId, deviceName, port} на 255.255.255.255:PORT
/// - TCP канал данных: length-prefixed кадры (4 байта big-endian длина + UTF-8 JSON)
///   сообщения hello / entry / historyRequest / historyResponse
///
/// Реализовано только на системной сети (.NET BCL): UdpClient + TcpListener/TcpClient.
/// Без внешних зависимостей (mDNS/WebSocket больше не используются).
/// </summary>
public class SyncEngine : IDisposable
{
    /// <summary>Новые записи от других устройств.</summary>
    public event Action<ClipEntry>? OnIncomingEntry;

    /// <summary>Изменение списка обнаруженных пиров.</summary>
    public event Action<List<PeerInfo>>? OnPeersChanged;

    /// <summary>Ошибка инициализации.</summary>
    public event Action<string>? OnError;

    /// <summary>
    /// Провайдер последних записей истории (для ответа на historyRequest).
    /// Устанавливается из AppState; если не задан — история не отдаётся.
    /// </summary>
    public Func<List<ClipEntry>>? HistoryProvider { get; set; }

    private const int DefaultPort = 8765;
    private const int MaxMessageSize = 4 * 1024 * 1024; // 4 МБ на сообщение
    private static readonly TimeSpan DiscoveryInterval = TimeSpan.FromSeconds(5);
    private static readonly TimeSpan PeerTimeout = TimeSpan.FromSeconds(30);
    private static readonly TimeSpan ManualConnectTimeout = TimeSpan.FromSeconds(10);

    private readonly SettingsStore _settings;
    private readonly JsonSerializerOptions _jsonOptions = new() { PropertyNameCaseInsensitive = true };

    /// <summary>Пир: адрес + время последнего подтверждения жизни.</summary>
    private sealed class PeerState
    {
        public required PeerInfo Info { get; init; }
        public DateTime LastSeenUtc { get; set; }
    }

    private readonly ConcurrentDictionary<string, PeerState> _peers = new();

    /// <summary>Исходящие TCP-соединения по deviceId (ключ словаря _peers).</summary>
    private readonly ConcurrentDictionary<string, TcpConnection> _outbound = new();
    /// <summary>Входящие TCP-соединения по endpoint.</summary>
    private readonly ConcurrentDictionary<string, TcpConnection> _inbound = new();

    private UdpClient? _udp;
    private TcpListener? _tcpListener;
    private CancellationTokenSource? _cts;
    private volatile bool _running;
    private bool _disposed;
    private int _listenPort;

    /// <summary>Порт, на котором это устройство слушает (0 если не запущен).</summary>
    public int ListenPort => _listenPort;

    /// <summary>Локальный адрес этого устройства (host:port) для ручного подключения.</summary>
    public string LocalAddress => _listenPort > 0 ? $"{GetLocalIPAddress()}:{_listenPort}" : "сервер не запущен";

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
            StartUdpDiscovery();
            StartTcpListener();
            _ = Task.Run(PrunePeersLoopAsync);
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

        try { _cts?.Cancel(); } catch { }

        foreach (var conn in _outbound.Values)
        {
            try { conn.Dispose(); } catch { }
        }
        _outbound.Clear();

        foreach (var conn in _inbound.Values)
        {
            try { conn.Dispose(); } catch { }
        }
        _inbound.Clear();

        try { _udp?.Close(); } catch { }
        _udp = null;

        try { _tcpListener?.Stop(); } catch { }
        _tcpListener = null;

        _listenPort = 0;
        _peers.Clear();
        PublishPeers();
    }

    public void Dispose()
    {
        if (!_disposed)
        {
            _disposed = true;
            Stop();
            _cts?.Dispose();
            _cts = null;
        }
    }

    // MARK: - UDP broadcast discovery

    private void StartUdpDiscovery()
    {
        var port = ResolveListenPort();

        _udp = new UdpClient(AddressFamily.InterNetwork);
        _udp.Client.SetSocketOption(SocketOptionLevel.Socket, SocketOptionName.ReuseAddress, true);
        _udp.Client.Bind(new IPEndPoint(IPAddress.Any, port));
        _udp.EnableBroadcast = true;

        _ = Task.Run(UdpReceiveLoopAsync);
        _ = Task.Run(UdpAnnounceLoopAsync);
    }

    /// <summary>
    /// Периодически рассылает discover-датаграмму всем в подсети (broadcast).
    /// </summary>
    private async Task UdpAnnounceLoopAsync()
    {
        var token = _cts?.Token ?? default;
        while (_running && !token.IsCancellationRequested)
        {
            try
            {
                var message = new SyncMessage
                {
                    Type = "discover",
                    DeviceId = _settings.DeviceId,
                    DeviceName = _settings.DeviceName,
                    Port = _settings.ListenPort > 0 ? _settings.ListenPort : DefaultPort
                };
                var bytes = JsonSerializer.SerializeToUtf8Bytes(message, _jsonOptions);

                foreach (var endpoint in BroadcastEndpoints(ResolveListenPort()))
                {
                    try
                    {
                        await _udp!.SendAsync(bytes, bytes.Length, endpoint);
                    }
                    catch
                    {
                        // Сеть недоступна — попробуем на следующем витке
                    }
                }
            }
            catch
            {
                // Ошибка сериализации/отправки — продолжим позже
            }

            try { await Task.Delay(DiscoveryInterval, token); }
            catch (OperationCanceledException) { break; }
        }
    }

    private async Task UdpReceiveLoopAsync()
    {
        var token = _cts?.Token ?? default;
        while (_running && !token.IsCancellationRequested)
        {
            try
            {
                var result = await _udp!.ReceiveAsync(token);
                HandleDiscoveryDatagram(result);
            }
            catch (OperationCanceledException)
            {
                break;
            }
            catch
            {
                if (!_running) break;
                await Task.Delay(200, token).ConfigureAwait(false);
            }
        }
    }

    private void HandleDiscoveryDatagram(UdpReceiveResult result)
    {
        try
        {
            var message = JsonSerializer.Deserialize<SyncMessage>(result.Buffer, _jsonOptions);
            if (message == null) return;
            if (string.IsNullOrEmpty(message.DeviceId) || message.DeviceId == _settings.DeviceId) return;

            var host = ((IPEndPoint?)result.RemoteEndPoint)?.Address.ToString() ?? "unknown";
            var port = _settings.ListenPort > 0 ? _settings.ListenPort : DefaultPort;

            switch (message.Type.ToLowerInvariant())
            {
                case "discover":
                    // Чужой discover — отвечаем своим hello в unicast и подключаемся.
                    var peerPort = message.Port > 0 ? message.Port : port;
                    TouchPeer(message.DeviceId, message.DeviceName, host, peerPort);
                    _ = SendUdpAsync(new SyncMessage
                    {
                        Type = "hello",
                        DeviceId = _settings.DeviceId,
                        DeviceName = _settings.DeviceName,
                        Port = ResolveListenPort()
                    }, result.RemoteEndPoint);
                    EnsureOutboundConnected(message.DeviceId, host, peerPort);
                    break;

                case "hello":
                    // Пир подтвердил своё существование — обновляем и подключаемся.
                    var helloPort = message.Port > 0 ? message.Port : port;
                    TouchPeer(message.DeviceId, message.DeviceName, host, helloPort);
                    EnsureOutboundConnected(message.DeviceId, host, helloPort);
                    break;
            }
        }
        catch
        {
            // Битый JSON — проигнорируем
        }
    }

    private async Task SendUdpAsync(SyncMessage message, IPEndPoint? endpoint)
    {
        try
        {
            var udp = _udp;
            if (udp == null || endpoint == null) return;
            var bytes = JsonSerializer.SerializeToUtf8Bytes(message, _jsonOptions);
            await udp.SendAsync(bytes, bytes.Length, endpoint);
        }
        catch
        {
            // Не удалось отправить — не критично
        }
    }

    /// <summary>
    /// Broadcast-адреса для объявления: 255.255.255.255 + directed broadcast
    /// каждой активной IPv4-подсети (чтобы работало за разными масками).
    /// </summary>
    private static IEnumerable<IPEndPoint> BroadcastEndpoints(int port)
    {
        var endpoints = new List<IPEndPoint> { new(IPAddress.Broadcast, port) };
        try
        {
            foreach (var net in NetworkInterface.GetAllNetworkInterfaces())
            {
                if (net.OperationalStatus != OperationalStatus.Up) continue;
                if (net.NetworkInterfaceType == NetworkInterfaceType.Loopback) continue;

                foreach (var ua in net.GetIPProperties().UnicastAddresses)
                {
                    var addr = ua.Address;
                    var mask = ua.IPv4Mask;
                    if (addr.AddressFamily != AddressFamily.InterNetwork || mask == null) continue;

                    var bcast = GetBroadcastAddress(addr, mask);
                    if (bcast != null)
                        endpoints.Add(new IPEndPoint(bcast, port));
                }
            }
        }
        catch
        {
            // Сеть недоступна — только global broadcast
        }
        return endpoints.Distinct().ToList();
    }

    private static IPAddress? GetBroadcastAddress(IPAddress address, IPAddress mask)
    {
        var addrBytes = address.GetAddressBytes();
        var maskBytes = mask.GetAddressBytes();

        var result = new byte[4];
        for (int i = 0; i < 4; i++)
            result[i] = (byte)(addrBytes[i] | (byte)(maskBytes[i] ^ 0xFF));

        return new IPAddress(result);
    }

    // MARK: - TCP data channel

    private void StartTcpListener()
    {
        var port = ResolveListenPort();

        _tcpListener = new TcpListener(IPAddress.Any, port);
        _tcpListener.Start();
        _listenPort = ((IPEndPoint)_tcpListener.LocalEndpoint).Port;

        _ = Task.Run(AcceptTcpLoopAsync);
    }

    private async Task AcceptTcpLoopAsync()
    {
        var token = _cts?.Token ?? default;
        while (_running && !token.IsCancellationRequested)
        {
            try
            {
                var client = await _tcpListener!.AcceptTcpClientAsync(token);
                client.NoDelay = true;
                _ = Task.Run(() => HandleInboundConnectionAsync(client, token), token);
            }
            catch (OperationCanceledException)
            {
                break;
            }
            catch
            {
                if (!_running) break;
                try { await Task.Delay(200, token); } catch (OperationCanceledException) { break; }
            }
        }
    }

    private async Task HandleInboundConnectionAsync(TcpClient client, CancellationToken token)
    {
        var key = client.Client.RemoteEndPoint?.ToString() ?? Guid.NewGuid().ToString("N");
        var connection = new TcpConnection(client);
        _inbound[key] = connection;

        try
        {
            // Приветствие, чтобы удалённая сторона узнала нас
            await connection.SendJsonAsync(new SyncMessage
            {
                Type = "hello",
                DeviceId = _settings.DeviceId,
                DeviceName = _settings.DeviceName
            }, token);

            await ReceiveLoopAsync(connection, token);
        }
        catch
        {
            // Соединение разорвано — штатная ситуация
        }
        finally
        {
            _inbound.TryRemove(key, out _);
            connection.Dispose();
        }
    }

    private async Task ReceiveLoopAsync(TcpConnection connection, CancellationToken token)
    {
        var remoteHost = connection.RemoteHost;
        var remotePort = connection.RemotePort;

        while (_running && !token.IsCancellationRequested)
        {
            var header = await connection.ReadExactAsync(4, token);
            if (header == null) break;

            var length = ((int)header[0] << 24) | (header[1] << 16) | (header[2] << 8) | header[3];
            if (length <= 0 || length > MaxMessageSize) break;

            var payload = await connection.ReadExactAsync(length, token);
            if (payload == null) break;

            ProcessMessage(payload, remoteHost, remotePort);
        }
    }

    private void ProcessMessage(byte[] payload, string remoteHost, int remotePort)
    {
        try
        {
            var message = JsonSerializer.Deserialize<SyncMessage>(payload, _jsonOptions);
            if (message == null) return;

            switch (message.Type.ToLowerInvariant())
            {
                case "hello":
                    if (!string.IsNullOrEmpty(message.DeviceId) && message.DeviceId != _settings.DeviceId)
                    {
                        // Пир подтвердил TCP-соединение — обновляем lastSeen и адрес.
                        TouchPeer(message.DeviceId, message.DeviceName, remoteHost, remotePort);
                    }
                    break;

                case "entry":
                    if (message.Entry != null)
                        EmitIncomingEntry(message.Entry);
                    break;

                case "historyrequest":
                    // Пир запросил историю — отвечаем своим historyResponse
                    _ = Task.Run(async () =>
                    {
                        var entries = HistoryProvider?.Invoke() ?? new List<ClipEntry>();
                        var reply = new SyncMessage
                        {
                            Type = "historyResponse",
                            DeviceId = _settings.DeviceId,
                            DeviceName = _settings.DeviceName,
                            Entries = entries
                        };
                        await BroadcastRawAsync(reply);
                    });
                    break;

                case "historyresponse":
                    foreach (var entry in message.Entries)
                        EmitIncomingEntry(entry);
                    break;
            }
        }
        catch (JsonException)
        {
            // Невалидный JSON — проигнорируем
        }
    }

    private void EmitIncomingEntry(ClipEntry entry)
    {
        if (entry.SourceDeviceId == _settings.DeviceId)
            return;

        OnIncomingEntry?.Invoke(entry);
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

        await BroadcastRawAsync(message);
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

        await BroadcastRawAsync(message);
    }

    private async Task BroadcastRawAsync(SyncMessage message)
    {
        var token = _cts?.Token ?? default;
        byte[] bytes;
        try
        {
            bytes = JsonSerializer.SerializeToUtf8Bytes(message, _jsonOptions);
        }
        catch (JsonException)
        {
            return;
        }

        // Исходящие соединения
        foreach (var kvp in _outbound)
        {
            try
            {
                await kvp.Value.SendJsonRawAsync(bytes, token);
            }
            catch
            {
                // Соединение разорвано — удалится в своём receive-цикле
            }
        }

        // Входящие соединения
        foreach (var kvp in _inbound)
        {
            try
            {
                await kvp.Value.SendJsonRawAsync(bytes, token);
            }
            catch
            {
                _inbound.TryRemove(kvp.Key, out _);
            }
        }
    }

    // MARK: - Outbound TCP connections

    /// <summary>
    /// Ручное подключение к пиру по host:port.
    /// Бросает исключение, если не удалось подключиться (UI показывает ошибку).
    /// </summary>
    public async Task ConnectToPeerManuallyAsync(string host, int port)
    {
        if (!_running)
            throw new InvalidOperationException("Синхронизация не запущена (включите её в настройках)");

        using var timeoutCts = new CancellationTokenSource(ManualConnectTimeout);
        using var linked = CancellationTokenSource.CreateLinkedTokenSource(_cts?.Token ?? default, timeoutCts.Token);

        var client = new TcpClient { NoDelay = true };
        try
        {
            await client.ConnectAsync(host, port, linked.Token);
        }
        catch (Exception ex)
        {
            client.Dispose();
            throw new InvalidOperationException($"Не удалось подключиться к {host}:{port}: {ex.Message}", ex);
        }

        var deviceId = $"manual-{host}:{port}";
        var connection = new TcpConnection(client);
        _outbound[deviceId] = connection;
        TouchPeer(deviceId, $"{host}:{port}", host, port);

        // Цикл приёма работает в фоне; при обрыве соединение убирается из словаря.
        _ = Task.Run(async () =>
        {
            try
            {
                await connection.SendJsonAsync(new SyncMessage
                {
                    Type = "hello",
                    DeviceId = _settings.DeviceId,
                    DeviceName = _settings.DeviceName
                }, _cts?.Token ?? default);

                await ReceiveLoopAsync(connection, _cts?.Token ?? default);
            }
            catch
            {
                // Соединение разорвано — уберём из исходящих
            }
            finally
            {
                _outbound.TryRemove(deviceId, out _);
                connection.Dispose();
            }
        });
    }

    private void EnsureOutboundConnected(string deviceId, string host, int port)
    {
        if (!_running) return;
        if (_outbound.ContainsKey(deviceId)) return;

        _ = Task.Run(async () =>
        {
            var attempt = 0;
            while (_running)
            {
                try
                {
                    await ConnectOutboundAsync(deviceId, host, port);
                    return; // успех — цикл завершения
                }
                catch
                {
                    attempt++;
                    var delay = Math.Min(30, Math.Pow(2, Math.Min(attempt, 5)));
                    try { await Task.Delay(TimeSpan.FromSeconds(delay)); }
                    catch (OperationCanceledException) { return; }
                }
            }
        });
    }

    private async Task ConnectOutboundAsync(string deviceId, string host, int port)
    {
        var client = new TcpClient { NoDelay = true };
        await client.ConnectAsync(host, port);

        var connection = new TcpConnection(client);
        _outbound[deviceId] = connection;

        try
        {
            // Приветствие + запрос истории
            await connection.SendJsonAsync(new SyncMessage
            {
                Type = "hello",
                DeviceId = _settings.DeviceId,
                DeviceName = _settings.DeviceName
            }, _cts?.Token ?? default);

            await connection.SendJsonAsync(new SyncMessage
            {
                Type = "historyRequest",
                DeviceId = _settings.DeviceId,
                DeviceName = _settings.DeviceName
            }, _cts?.Token ?? default);

            await ReceiveLoopAsync(connection, _cts?.Token ?? default);
        }
        finally
        {
            _outbound.TryRemove(deviceId, out _);
            connection.Dispose();
        }
    }

    // MARK: - Peers

    private void TouchPeer(string deviceId, string deviceName, string host, int port)
    {
        var info = new PeerInfo
        {
            DeviceId = deviceId,
            DisplayName = string.IsNullOrEmpty(deviceName) ? deviceId : deviceName,
            Host = host,
            Port = port
        };

        _peers[deviceId] = new PeerState { Info = info, LastSeenUtc = DateTime.UtcNow };
        PublishPeers();
    }

    private void PrunePeersLoopAsync()
    {
        var token = _cts?.Token ?? default;
        while (_running && !token.IsCancellationRequested)
        {
            try { Task.Delay(TimeSpan.FromSeconds(5), token).GetAwaiter().GetResult(); }
            catch (OperationCanceledException) { break; }

            var now = DateTime.UtcNow;
            var removed = false;
            foreach (var kvp in _peers)
            {
                if (now - kvp.Value.LastSeenUtc > PeerTimeout)
                {
                    _peers.TryRemove(kvp.Key, out _);
                    removed = true;
                }
            }
            if (removed) PublishPeers();
        }
    }

    private void PublishPeers()
    {
        var list = _peers.Values.Select(p => p.Info).ToList();
        OnPeersChanged?.Invoke(list);
    }

    private int ResolveListenPort()
    {
        var port = _settings.ListenPort;
        return port > 0 && port <= 65535 ? port : DefaultPort;
    }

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

    // MARK: - TCP connection wrapper

    /// <summary>
    /// Тонкая обёртка над TcpClient: сериализует записи в поток
    /// (SemaphoreSlim) и предоставляет ReadExactAsync для length-prefixed кадров.
    /// </summary>
    private sealed class TcpConnection : IDisposable
    {
        private readonly TcpClient _client;
        private readonly NetworkStream _stream;
        private readonly SemaphoreSlim _writeLock = new(1, 1);

        public string RemoteHost { get; }
        public int RemotePort { get; }

        public TcpConnection(TcpClient client)
        {
            _client = client;
            _stream = client.GetStream();

            var host = "unknown";
            var port = 0;
            if (client.Client.RemoteEndPoint is IPEndPoint ep)
            {
                host = ep.Address.ToString();
                port = ep.Port;
            }
            RemoteHost = host;
            RemotePort = port;
        }

        public async Task SendJsonAsync(SyncMessage message, CancellationToken token)
        {
            var bytes = JsonSerializer.SerializeToUtf8Bytes(message, new JsonSerializerOptions());
            await SendJsonRawAsync(bytes, token);
        }

        public async Task SendJsonRawAsync(byte[] payload, CancellationToken token)
        {
            await _writeLock.WaitAsync(token);
            try
            {
                var header = new byte[4];
                header[0] = (byte)(payload.Length >> 24);
                header[1] = (byte)(payload.Length >> 16);
                header[2] = (byte)(payload.Length >> 8);
                header[3] = (byte)payload.Length;

                await _stream.WriteAsync(header, token);
                await _stream.WriteAsync(payload, token);
                await _stream.FlushAsync(token);
            }
            finally
            {
                _writeLock.Release();
            }
        }

        /// <summary>
        /// Прочитать ровно count байт или вернуть null (соединение закрыто/ошибка).
        /// </summary>
        public async Task<byte[]?> ReadExactAsync(int count, CancellationToken token)
        {
            var buffer = new byte[count];
            var offset = 0;
            while (offset < count)
            {
                int read;
                try
                {
                    read = await _stream.ReadAsync(buffer.AsMemory(offset, count - offset), token);
                }
                catch
                {
                    return null;
                }
                if (read == 0) return null; // закрыто удалённой стороной
                offset += read;
            }
            return buffer;
        }

        public void Dispose()
        {
            try { _stream.Dispose(); } catch { }
            try { _client.Close(); } catch { }
            _writeLock.Dispose();
        }
    }
}