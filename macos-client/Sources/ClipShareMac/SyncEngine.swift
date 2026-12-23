import Foundation
import Network
import CryptoKit

/// P2P-синхронизация буфера обмена через локальную сеть.
///
/// Протокол полностью совместим с JVM-версией (Ktor + JmDNS):
/// - mDNS: сервис `_clipshare._tcp.local`, TXT-ключи deviceId/deviceName/port
/// - WebSocket: JSON-сообщения hello / entry / historyRequest / historyResponse
///
/// Реализовано на системных фреймворках: Network (NWListener/NWConnection
/// + NetService/NetServiceBrowser) — без внешних зависимостей.
final class SyncEngine: NSObject {
    /// Новые записи от других устройств.
    var onIncomingEntry: ((ClipEntry) -> Void)?
    /// Изменение списка обнаруженных пиров.
    var onPeersChanged: (([PeerInfo]) -> Void)?
    /// Ошибка инициализации (например, порт занят).
    var onError: ((String) -> Void)?
    /// Локальный адрес этого устройства для ручного подключения (host:port).
    private var localAddressValue: String = ""

    private let settings: SettingsStore
    /// Провайдер истории для ответов на historyRequest (устанавливается из AppState).
    var historyProvider: (() -> [ClipEntry])?
    private var listener: NWListener?
    private var connections: [NWConnection] = []
    private var mdnsService: NetService?
    private var mdnsBrowser: NetServiceBrowser?
    private var resolvedServices: [String: NetService] = [:]
    private let resolvedServicesLock = NSLock()
    private let stateQueue = DispatchQueue(label: "com.clipshare.sync.state")
    private var peers: [String: PeerInfo] = [:]
    private var running = false

    init(settings: SettingsStore) {
        self.settings = settings
    }

    deinit { stop() }

    /// Локальный адрес этого устройства для ручного подключения (host:port).
    var localAddress: String {
        if localAddressValue.isEmpty {
            return "сервер не запущен"
        }
        return localAddressValue
    }

    // MARK: - Lifecycle

    func start() {
        guard !running else { return }
        running = true
        startListener()
        startMdnsDiscovery()
        // mDNS-реклама запустится после того, как listener will в .ready
        // (см. stateUpdateHandler в startListener)
    }

    func stop() {
        running = false
        stateQueue.sync {
            connections.forEach { $0.cancel() }
            connections.removeAll()
            peers.removeAll()
        }
        outboundTasksLock.lock()
        outboundTasks.values.forEach { $0.cancel() }
        outboundTasks.removeAll()
        outboundTasksLock.unlock()
        mdnsBrowser?.stop()
        mdnsBrowser = nil
        mdnsService?.stop()
        mdnsService = nil
        resolvedServicesLock.lock()
        resolvedServices.removeAll()
        resolvedServicesLock.unlock()
        listener?.cancel()
        listener = nil
        publishPeers()
    }

    // MARK: - Broadcasting

    /// Разослать запись буфера всем подключённым устройствам.
    func broadcast(_ entry: ClipEntry) {
        guard settings.syncEnabled else { return }
        let message = SyncMessage(type: "entry",
                                  deviceId: settings.deviceId,
                                  deviceName: settings.deviceName,
                                  entry: entry)
        guard let data = try? JSONEncoder().encode(message) else { return }
        let text = String(decoding: data, as: UTF8.self)
        stateQueue.sync {
            for connection in connections {
                send(text, on: connection)
            }
        }
    }

    /// Запросить историю у всех подключённых устройств.
    func requestHistory() {
        guard settings.syncEnabled else { return }
        let message = SyncMessage(type: "historyRequest",
                                  deviceId: settings.deviceId,
                                  deviceName: settings.deviceName)
        guard let data = try? JSONEncoder().encode(message) else { return }
        let text = String(decoding: data, as: UTF8.self)
        stateQueue.sync {
            for connection in connections {
                send(text, on: connection)
            }
        }
    }

    // MARK: - WebSocket server (Network.framework)

    private func startListener() {
        do {
            let parameters = NWParameters.tcp
            parameters.allowLocalEndpointReuse = true
            // Accept any local connection; WS handshake проверяется в коде.
            listener = try NWListener(using: parameters, on: .any)
            listener?.newConnectionHandler = { [weak self] connection in
                self?.handleIncoming(connection)
            }
            listener?.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    if let port = self.listener?.port?.rawValue {
                        NSLog("[ClipShare] WebSocket server listening on port \(port)")
                        // Сохраняем локальный адрес для отображения в UI.
                        self.localAddressValue = "\(self.getLocalIPAddress()):\(port)"
                        // Порт известен — запускаем mDNS-рекламу.
                        self.startMdnsAdvertising()
                    }
                case .failed(let error):
                    NSLog("[ClipShare] listener failed: \(error)")
                    self.onError?("Сервер синхронизации: \(error.localizedDescription)")
                default:
                    break
                }
            }
            listener?.start(queue: DispatchQueue(label: "com.clipshare.listener"))
        } catch {
            onError?("Не удалось запустить сервер: \(error.localizedDescription)")
        }
    }

    private func handleIncoming(_ connection: NWConnection) {
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                // Сначала WS handshake (как делает Windows-сервер), затем кадры.
                self?.performHandshake(on: connection) {
                    self?.registerConnection(connection)
                    self?.receiveLoop(connection, buffer: Data())
                }
            case .failed, .cancelled:
                self?.removeConnection(connection)
            default:
                break
            }
        }
        connection.start(queue: DispatchQueue(label: "com.clipshare.conn"))
    }

    /// WebSocket handshake (RFC 6455): читаем HTTP Upgrade-запрос, отвечаем
    /// 101 Switching Protocols. Без этого Windows-клиент (ClientWebSocket)
    /// не может подключиться к macOS-серверу.
    private func performHandshake(on connection: NWConnection, completion: @escaping () -> Void) {
        var buffer = Data()
        func readNext() {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
                guard let self, self.running, error == nil else {
                    connection.cancel()
                    return
                }
                if let data { buffer.append(data) }

                if let headerEnd = buffer.range(of: Data("\r\n\r\n".utf8)) {
                    let headers = String(decoding: buffer[buffer.startIndex..<headerEnd.lowerBound], as: UTF8.self)
                    guard let key = Self.webSocketKey(from: headers) else {
                        // Не WS-запрос — закрываем соединение.
                        connection.cancel()
                        return
                    }
                    let accept = Self.webSocketAccept(for: key)
                    let response = "HTTP/1.1 101 Switching Protocols\r\n" +
                        "Upgrade: websocket\r\n" +
                        "Connection: Upgrade\r\n" +
                        "Sec-WebSocket-Accept: \(accept)\r\n" +
                        "\r\n"
                    let responseData = Data(response.utf8)
                    connection.send(content: responseData, completion: .contentProcessed { [weak self] _ in
                        guard let self else { return }
                        // Остаток после заголовков может содержать уже пришедшие WS-кадры.
                        let leftover = buffer.suffix(from: headerEnd.upperBound)
                        self.receiveLoop(connection, buffer: Data(leftover))
                        completion()
                    })
                    return
                }

                if isComplete {
                    connection.cancel()
                    return
                }
                readNext()
            }
        }
        readNext()
    }

    /// Извлекает значение заголовка Sec-WebSocket-Key из HTTP-запроса.
    private static func webSocketKey(from headers: String) -> String? {
        for line in headers.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.lowercased().hasPrefix("sec-websocket-key:") {
                return String(trimmed.dropFirst("sec-websocket-key:".count)).trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }

    /// Sec-WebSocket-Accept = base64(SHA1(key + GUID)), как требует RFC 6455.
    private static func webSocketAccept(for key: String) -> String {
        let combined = key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
        let digest = Insecure.SHA1.hash(data: Data(combined.utf8))
        return Data(digest).base64EncodedString()
    }

    private func registerConnection(_ connection: NWConnection) {
        stateQueue.sync { connections.append(connection) }
    }

    private func removeConnection(_ connection: NWConnection) {
        stateQueue.sync {
            connections.removeAll { $0 === connection }
        }
    }

    /// Читает WS-кадры, обрабатывает handshake и сообщения.
    private func receiveLoop(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, isComplete, error in
            guard let self, self.running else {
                connection.cancel()
                return
            }
            if let error {
                NSLog("[ClipShare] connection error: \(error)")
                self.removeConnection(connection)
                connection.cancel()
                return
            }
            var acc = buffer
            if let data { acc.append(data) }

            if isComplete {
                self.removeConnection(connection)
                connection.cancel()
                return
            }

            self.processFrames(acc, connection: connection) { remaining in
                self.receiveLoop(connection, buffer: remaining)
            }
        }
    }

    /// Разбирает буфер как поток WS-кадров; вызывает completion с остатком.
    /// Поддерживает фрагментированные сообщения (RFC 6455 секции 5.4, 5.5).
    private func processFrames(_ buffer: Data, connection: NWConnection, completion: @escaping (Data) -> Void) {
        let data = buffer
        var offset = 0
        var fragmentBuffer = Data()
        var fragmentOpcode: UInt8 = 0x1

        func nextFrame() -> (opcode: UInt8, payload: Data, final: Bool)? {
            guard data.count - offset >= 2 else { return nil }
            let b0 = data[data.startIndex + offset]
            let b1 = data[data.startIndex + offset + 1]
            let final = (b0 & 0x80) != 0
            let opcode = b0 & 0x0F
            let masked = (b1 & 0x80) != 0
            var length = Int(b1 & 0x7F)
            offset += 2

            if length == 126 {
                guard data.count - offset >= 2 else { return nil }
                length = Int(data[data.startIndex + offset]) << 8 | Int(data[data.startIndex + offset + 1])
                offset += 2
            } else if length == 127 {
                guard data.count - offset >= 8 else { return nil }
                length = 0
                for i in 0..<8 {
                    length = length << 8 | Int(data[data.startIndex + offset + i])
                }
                offset += 8
            }

            var maskKey = [UInt8](repeating: 0, count: 4)
            if masked {
                guard data.count - offset >= 4 else { return nil }
                for i in 0..<4 { maskKey[i] = data[data.startIndex + offset + i] }
                offset += 4
            }

            guard data.count - offset >= length else { return nil }
            var payload = Data(data[data.startIndex + offset ..< data.startIndex + offset + length])
            offset += length
            if masked {
                for i in 0..<payload.count {
                    payload[payload.startIndex + i] ^= maskKey[i % 4]
                }
            }
            return (opcode, payload, final)
        }

        while let frame = nextFrame() {
            switch frame.opcode {
            case 0x0: // continuation
                fragmentBuffer.append(frame.payload)
                if frame.final {
                    // Завершили фрагментированное сообщение
                    if let message = String(data: fragmentBuffer, encoding: .utf8) {
                        self.handleMessage(message, from: connection)
                    }
                    fragmentBuffer = Data()
                    fragmentOpcode = 0x1
                }
            case 0x1: // text
                if !frame.final {
                    // Начало фрагментированного сообщения
                    fragmentOpcode = frame.opcode
                    fragmentBuffer = frame.payload
                } else {
                    if let message = String(data: frame.payload, encoding: .utf8) {
                        self.handleMessage(message, from: connection)
                    }
                }
            case 0x8: // close
                connection.cancel()
                removeConnection(connection)
                completion(Data(data.suffix(from: data.startIndex + offset)))
                return
            case 0x9: // ping -> pong
                sendFrame(opcode: 0xA, payload: frame.payload, on: connection)
            case 0xA: // pong
                break
            default:
                break
            }
        }
        completion(Data(data.suffix(from: data.startIndex + offset)))
    }

    /// Отправляет текстовый WS-кадр (без маски — как того требует RFC 6455
    /// для сервера; клиентские фреймы маскируются клиентом).
    private func send(_ text: String, on connection: NWConnection) {
        sendFrame(opcode: 0x1, payload: Data(text.utf8), on: connection)
    }

    private func sendFrame(opcode: UInt8, payload: Data, on connection: NWConnection) {
        var header = Data()
        header.append(0x80 | opcode) // FIN + opcode
        let length = payload.count
        if length < 126 {
            header.append(UInt8(length))
        } else if length < 65536 {
            header.append(126)
            header.append(UInt8(length >> 8))
            header.append(UInt8(length & 0xFF))
        } else {
            header.append(127)
            for i in (0..<8).reversed() {
                header.append(UInt8((length >> (8 * i)) & 0xFF))
            }
        }
        var frame = header
        frame.append(payload)
        connection.send(content: frame, completion: .contentProcessed { _ in })
    }

    // MARK: - Protocol messages

    private func handleMessage(_ raw: String, from connection: NWConnection?) {
        guard let data = raw.data(using: .utf8),
              let msg = try? JSONDecoder().decode(SyncMessage.self, from: data)
        else { return }

        switch msg.type {
        case "hello":
            guard msg.deviceId != settings.deviceId, !msg.deviceId.isEmpty else { return }
            let peer = PeerInfo(deviceId: msg.deviceId,
                                displayName: msg.deviceName.isEmpty ? msg.deviceId : msg.deviceName,
                                host: "remote",
                                port: 0)
            addPeer(peer)
            // Ответное приветствие, чтобы удалённая сторона узнала нас.
            let reply = SyncMessage(type: "hello",
                                    deviceId: settings.deviceId,
                                    deviceName: settings.deviceName)
            if let connection {
                send(String(decoding: try! JSONEncoder().encode(reply), as: UTF8.self), on: connection)
            }
        case "entry":
            if let entry = msg.entry {
                emitIncoming(entry)
            }
        case "historyRequest":
            // Пир запросил историю — отправляем свою реальную историю.
            let entries = historyProvider?() ?? []
            let reply = SyncMessage(type: "historyResponse",
                                    deviceId: settings.deviceId,
                                    deviceName: settings.deviceName,
                                    entries: entries)
            if let connection {
                send(String(decoding: try! JSONEncoder().encode(reply), as: UTF8.self), on: connection)
            }
        case "historyResponse":
            for entry in msg.entries {
                emitIncoming(entry)
            }
        default:
            break
        }
    }

    private func emitIncoming(_ entry: ClipEntry) {
        guard entry.sourceDeviceId != settings.deviceId else { return }
        onIncomingEntry?(entry)
    }

    // MARK: - Peers

    private func addPeer(_ peer: PeerInfo) {
        stateQueue.sync { peers[peer.deviceId] = peer }
        publishPeers()
    }

    private func removePeer(deviceId: String) {
        stateQueue.sync { peers.removeValue(forKey: deviceId) }
        publishPeers()
    }

    private func publishPeers() {
        let list = stateQueue.sync { Array(peers.values) }
        DispatchQueue.main.async { [weak self] in
            guard self?.running == true else { return }
            self?.onPeersChanged?(list)
        }
    }

    // MARK: - mDNS

    private var outboundTasks: [String: URLSessionWebSocketTask] = [:]
    private let outboundQueue = DispatchQueue(label: "com.clipshare.outbound")
    private let outboundTasksLock = NSLock()

    private func connectToPeer(_ peer: PeerInfo) {
        outboundTasksLock.lock()
        guard outboundTasks[peer.deviceId] == nil else {
            outboundTasksLock.unlock()
            return
        }
        let task = makeWebSocketTask(host: peer.host, port: peer.port)
        outboundTasks[peer.deviceId] = task
        outboundTasksLock.unlock()
        runOutbound(task, peer: peer)
    }

    /// Ручное подключение к пиру по host:port (fallback, если mDNS не работает).
    /// Аналог `connectTo(address:)` в JVM-версии.
    func connectToPeerManually(host: String, port: Int) {
        let peer = PeerInfo(deviceId: "manual-\(host):\(port)",
                            displayName: "\(host):\(port)",
                            host: host,
                            port: port)
        addPeer(peer)
        connectToPeer(peer)
    }

    private func startMdnsAdvertising() {
        guard running else { return }
        guard let port = listener?.port?.rawValue else {
            NSLog("[ClipShare] mDNS advertising skipped: listener port not ready")
            return
        }
        NSLog("[ClipShare] Starting mDNS advertising on port \(port)")
        let service = NetService(domain: "local.",
                                 type: "_clipshare._tcp.",
                                 name: "ClipShare-\(settings.deviceId)",
                                 port: Int32(port))
        // TXT record — это Data (серилизованный словарь).
        let txtDict: [String: Data] = [
            "deviceId": Data(settings.deviceId.utf8),
            "deviceName": Data(settings.deviceName.utf8),
            "port": Data("\(port)".utf8),
        ]
        _ = service.setTXTRecord(NetService.data(fromTXTRecord: txtDict))
        mdnsService = service
        service.publish(options: [])
    }

    private func startMdnsDiscovery() {
        let browser = NetServiceBrowser()
        browser.delegate = self
        browser.searchForServices(ofType: "_clipshare._tcp.", inDomain: "local.")
        mdnsBrowser = browser
    }
}

extension SyncEngine: NetServiceBrowserDelegate, NetServiceDelegate {
    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        service.delegate = self
        resolvedServicesLock.lock()
        resolvedServices[service.name] = service
        resolvedServicesLock.unlock()
        service.resolve(withTimeout: 5.0)
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didNotSearch errorDict: [String: NSNumber]) {
        NSLog("[ClipShare] mDNS search failed: \(errorDict)")
    }

    func netServiceDidResolveAddress(_ sender: NetService) {
        guard running else { return }
        guard let txtData = sender.txtRecordData(), !txtData.isEmpty else { return }
        let txtDict = NetService.dictionary(fromTXTRecord: txtData)
        var values: [String: String] = [:]
        for (key, value) in txtDict {
            values[key] = String(decoding: value, as: UTF8.self)
        }
        guard let id = values["deviceId"], id != settings.deviceId else { return }
        let name = values["deviceName"] ?? id
        let port = Int(values["port"] ?? "") ?? Int(sender.port)
        let host = sender.addresses?.compactMap { data -> String? in
            guard let addr = sockaddrToHostString(data) else { return nil }
            return addr
        }.first ?? "unknown"

        let peer = PeerInfo(deviceId: id, displayName: name, host: host, port: port)
        addPeer(peer)
        connectToPeer(peer)
    }

    func netService(_ sender: NetService, didNotResolve errorDict: [String: NSNumber]) {
        NSLog("[ClipShare] mDNS resolve failed: \(errorDict)")
    }

    func netServiceDidStop(_ sender: NetService) {
        resolvedServicesLock.lock()
        resolvedServices.removeValue(forKey: sender.name)
        resolvedServicesLock.unlock()
        if let txtData = sender.txtRecordData() {
            let txtDict = NetService.dictionary(fromTXTRecord: txtData)
            if let idData = txtDict["deviceId"] {
                let id = String(decoding: idData, as: UTF8.self)
                removePeer(deviceId: id)
            }
        }
    }

    private func sockaddrToHostString(_ data: Data) -> String? {
        guard data.count >= MemoryLayout<sockaddr_in>.size else { return nil }
        var addr = data.withUnsafeBytes { raw -> sockaddr_in in
            raw.load(as: sockaddr_in.self)
        }
        var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        guard inet_ntop(AF_INET, &addr.sin_addr, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil else {
            return nil
        }
        return String(cString: buffer)
    }

    // MARK: - Outbound WebSocket client helpers

    private func makeWebSocketTask(host: String, port: Int) -> URLSessionWebSocketTask {
        var components = URLComponents()
        components.scheme = "ws"
        components.host = host
        components.port = port
        components.path = "/sync"
        let url = components.url!
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 10
        let session = URLSession(configuration: config)
        return session.webSocketTask(with: url)
    }

    /// Рекурсивный цикл с экспоненциальным backoff (1с → 30с), как в JVM-версии.
    private func runOutbound(_ task: URLSessionWebSocketTask, peer: PeerInfo, backoff: TimeInterval = 1) {
        guard running else { task.cancel(); return }
        task.resume()

        // Приветствие + запрос истории при каждом (пере)подключении.
        sendJSON(SyncMessage(type: "hello", deviceId: settings.deviceId, deviceName: settings.deviceName), task: task)
        sendJSON(SyncMessage(type: "historyRequest", deviceId: settings.deviceId, deviceName: settings.deviceName), task: task)

        task.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let message):
                if case .string(let text) = message {
                    self.handleMessage(text, from: nil)
                }
                self.runOutbound(task, peer: peer)
            case .failure:
                outboundTasksLock.lock()
                if outboundTasks[peer.deviceId] === task {
                    outboundTasks.removeValue(forKey: peer.deviceId)
                }
                outboundTasksLock.unlock()
                // Переподключение с задержкой (до 30с).
                let delay = min(backoff * 2, 30)
                DispatchQueue.global().asyncAfter(deadline: .now() + backoff) {
                    self.runOutbound(self.makeWebSocketTask(host: peer.host, port: peer.port), peer: peer, backoff: delay)
                }
            }
        }
    }

    private func sendJSON(_ message: SyncMessage, task: URLSessionWebSocketTask) {
        guard let data = try? JSONEncoder().encode(message) else { return }
        task.send(.string(String(decoding: data, as: UTF8.self))) { _ in }
    }

    /// Возвращает первый внешний IPv4-адрес машины (для отображения host:port).
    private func getLocalIPAddress() -> String {
        var address = "127.0.0.1"
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0 else { return address }
        var current = ifaddr
        while let ptr = current {
            let interface = ptr.pointee
            let addrFamily = interface.ifa_addr.pointee.sa_family
            if addrFamily == UInt8(AF_INET) {
                let name = String(cString: interface.ifa_name)
                if name == "en0" || name == "en1" { // typical Wi-Fi/Ethernet
                    var hostName = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    getnameinfo(interface.ifa_addr, socklen_t(interface.ifa_addr.pointee.sa_len),
                               &hostName, socklen_t(hostName.count), nil, 0, NI_NUMERICHOST)
                    address = String(cString: hostName)
                    break
                }
            }
            current = interface.ifa_next
        }
        freeifaddrs(ifaddr)
        return address
    }
}
