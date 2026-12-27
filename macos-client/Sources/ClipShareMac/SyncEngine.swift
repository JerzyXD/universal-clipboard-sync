import Foundation

#if canImport(Darwin)
import Darwin
#endif

/// P2P-синхронизация буфера обмена через локальную сеть.
///
/// Протокол (одинаковый на macOS и Windows, порт по умолчанию 8765):
/// - UDP broadcast-обнаружение: периодические JSON-датаграммы
///   {"type":"discover"|"hello", deviceId, deviceName, port} на 255.255.255.255:PORT
/// - TCP канал данных: length-prefixed кадры (4 байта big-endian длина + UTF-8 JSON)
///   сообщения hello / entry / historyRequest / historyResponse
///
/// Реализовано на BSD-сокетах (POSIX) — без внешних зависимостей.
/// Старый стек (Network.framework + mDNS NetService) заменён этим протоколом.
final class SyncEngine {
    /// Новые записи от других устройств.
    var onIncomingEntry: ((ClipEntry) -> Void)?
    /// Изменение списка обнаруженных пиров.
    var onPeersChanged: (([PeerInfo]) -> Void)?
    /// Ошибка инициализации (например, порт занят).
    var onError: ((String) -> Void)?
    /// Провайдер последних записей истории (для ответа на historyRequest).
    var historyProvider: (() -> [ClipEntry])?

    private static let defaultPort = 8765
    private static let maxMessageSize = 4 * 1024 * 1024 // 4 МБ на сообщение
    private static let discoveryInterval: TimeInterval = 5
    private static let peerTimeout: TimeInterval = 30

    private let settings: SettingsStore
    private let stateQueue = DispatchQueue(label: "com.clipshare.sync.state")

    // Сокеты
    private var udpFD: Int32 = -1
    private var tcpFD: Int32 = -1
    private var listenPort = 0

    private var running = false

    // Пир: (инфо, время последнего подтверждения жизни)
    private var peers: [String: (info: PeerInfo, lastSeen: Date)] = [:]

    // TCP-соединения: исходящие по deviceId, входящие по "host:port"
    private let connLock = NSLock()
    private var outbound: [String: TCPConn] = [:]
    private var inbound: [String: TCPConn] = [:]

    init(settings: SettingsStore) {
        self.settings = settings
    }

    deinit { stop() }

    // MARK: - Lifecycle

    func start() {
        stateQueue.sync {
            guard !running else { return }
            running = true
        }

        startUDPDiscovery()
        startTCPListener()
        startPeerPruneTimer()
    }

    func stop() {
        stateQueue.sync {
            guard running else { return }
            running = false
        }

        connLock.lock()
        let allConns = Array(outbound.values) + Array(inbound.values)
        outbound.removeAll()
        inbound.removeAll()
        connLock.unlock()

        for conn in allConns {
            conn.close()
        }

        stateQueue.sync {
            peers.removeAll()
        }
        publishPeers()

        if udpFD >= 0 {
            shutdown(udpFD, SHUT_RDWR)
            close(udpFD)
            udpFD = -1
        }
        if tcpFD >= 0 {
            shutdown(tcpFD, SHUT_RDWR)
            close(tcpFD)
            tcpFD = -1
        }
        listenPort = 0
    }

    /// Порт, на котором это устройство слушает (0 если не запущен).
    var currentListenPort: Int {
        stateQueue.sync { listenPort }
    }

    /// Локальный адрес этого устройства (host:port) для ручного подключения.
    var localAddress: String {
        let port = currentListenPort
        guard port > 0 else { return "сервер не запущен" }
        return "\(Self.localIPAddress()):\(port)"
    }

    // MARK: - Broadcasting

    /// Разослать запись буфера всем подключённым устройствам.
    func broadcast(_ entry: ClipEntry) {
        guard settings.syncEnabled else { return }
        let message = SyncMessage(type: "entry",
                                  deviceId: settings.deviceId,
                                  deviceName: settings.deviceName,
                                  entry: entry)
        broadcastRaw(message)
    }

    /// Запросить историю у всех подключённых устройств.
    func requestHistory() {
        guard settings.syncEnabled else { return }
        let message = SyncMessage(type: "historyRequest",
                                  deviceId: settings.deviceId,
                                  deviceName: settings.deviceName)
        broadcastRaw(message)
    }

    private func broadcastRaw(_ message: SyncMessage) {
        guard let data = try? JSONEncoder().encode(message) else { return }

        connLock.lock()
        let conns = Array(outbound.values) + Array(inbound.values)
        connLock.unlock()

        for conn in conns {
            conn.send(data)
        }
    }

    // MARK: - UDP broadcast discovery

    private func startUDPDiscovery() {
        let port = Self.resolvedPort(settings.listenPort)

        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else {
            onError?("Не удалось создать UDP-сокет: \(String(cString: strerror(errno)))")
            return
        }

        var reuse: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse,
                   socklen_t(MemoryLayout<Int32>.size))

        var bcast: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &bcast,
                   socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_addr.s_addr = INADDR_ANY
        addr.sin_port = in_port_t(UInt16(port).bigEndian)

        let bindResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                bind(fd, saPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0 else {
            let err = String(cString: strerror(errno))
            close(fd)
            onError?("UDP-порт \(port) занят: \(err)")
            return
        }

        udpFD = fd
        stateQueue.sync { listenPort = port }

        // Приём датаграмм
        DispatchQueue.global(qos: .utility).async { [weak self] in
            self?.udpReceiveLoop(fd)
        }
        // Периодическое объявление
        DispatchQueue.global(qos: .utility).async { [weak self] in
            self?.udpAnnounceLoop(fd, port: port)
        }
    }

    private func udpReceiveLoop(_ fd: Int32) {
        var buffer = [UInt8](repeating: 0, count: 65536)
        var from = sockaddr_in()
        var fromLen = socklen_t(MemoryLayout<sockaddr_in>.size)

        while isRunning {
            let received = buffer.withUnsafeMutableBytes { raw -> ssize_t in
                withUnsafeMutablePointer(to: &from) { fromPtr in
                    fromPtr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                        recvfrom(fd, raw.baseAddress, raw.count, 0, saPtr, &fromLen)
                    }
                }
            }
            if received <= 0 {
                if !isRunning { break }
                // Временная ошибка — подождём и продолжим
                Thread.sleep(forTimeInterval: 0.2)
                continue
            }

            let data = Data(buffer[0..<received])
            let sender = from
            DispatchQueue.global(qos: .utility).async { [weak self] in
                self?.handleDiscoveryDatagram(data, from: sender)
            }
        }
    }

    private func udpAnnounceLoop(_ fd: Int32, port: Int) {
        let message = SyncMessage(type: "discover",
                                  deviceId: settings.deviceId,
                                  deviceName: settings.deviceName,
                                  port: port)
        guard let data = try? JSONEncoder().encode(message) else { return }

        while isRunning {
            for endpoint in Self.broadcastEndpoints(port: port) {
                Self.sendUDP(fd, data: data, to: endpoint)
            }
            Thread.sleep(forTimeInterval: Self.discoveryInterval)
        }
    }

    private func handleDiscoveryDatagram(_ data: Data, from sender: sockaddr_in) {
        guard isRunning else { return }
        guard let message = try? JSONDecoder().decode(SyncMessage.self, from: data) else { return }
        guard !message.deviceId.isEmpty, message.deviceId != settings.deviceId else { return }

        // Реальный адрес отправителя — из sockaddr датаграммы.
        var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        var senderAddr = sender
        var host = "unknown"
        if inet_ntop(AF_INET, &senderAddr.sin_addr, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil {
            host = String(cString: buffer)
        }
        let port = message.port > 0 ? message.port : Self.resolvedPort(settings.listenPort)

        switch message.type.lowercased() {
        case "discover":
            // Чужой discover — отвечаем своим hello в unicast на адрес отправителя
            // и подключаемся к его TCP-порту.
            touchPeer(message.deviceId, name: message.deviceName, host: host, port: port)
            let reply = SyncMessage(type: "hello",
                                    deviceId: settings.deviceId,
                                    deviceName: settings.deviceName,
                                    port: Self.resolvedPort(settings.listenPort))
            if let replyData = try? JSONEncoder().encode(reply) {
                let fd = currentUDPFD
                if fd >= 0 {
                    Self.sendUDP(fd, data: replyData, to: sender)
                }
            }
            ensureOutbound(deviceId: message.deviceId, host: host, port: port)

        case "hello":
            // Пир подтвердил своё существование — обновляем и подключаемся.
            touchPeer(message.deviceId, name: message.deviceName, host: host, port: port)
            ensureOutbound(deviceId: message.deviceId, host: host, port: port)

        default:
            break
        }
    }

    private var currentUDPFD: Int32 {
        stateQueue.sync { udpFD }
    }

    // MARK: - TCP data channel

    private func startTCPListener() {
        let port = Self.resolvedPort(settings.listenPort)

        let fd = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard fd >= 0 else {
            onError?("Не удалось создать TCP-сокет: \(String(cString: strerror(errno)))")
            return
        }

        var reuse: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse,
                   socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_addr.s_addr = INADDR_ANY
        addr.sin_port = in_port_t(UInt16(port).bigEndian)

        let bindResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                bind(fd, saPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0 else {
            let err = String(cString: strerror(errno))
            close(fd)
            onError?("TCP-порт \(port) занят: \(err)")
            return
        }

        guard listen(fd, 16) == 0 else {
            let err = String(cString: strerror(errno))
            close(fd)
            onError?("Не удалось слушать TCP-порт \(port): \(err)")
            return
        }

        tcpFD = fd
        stateQueue.sync { listenPort = port }

        DispatchQueue.global(qos: .utility).async { [weak self] in
            self?.acceptLoop(fd)
        }
    }

    private func acceptLoop(_ listenFD: Int32) {
        while isRunning {
            var addr = sockaddr_in()
            var len = socklen_t(MemoryLayout<sockaddr_in>.size)
            let fd = withUnsafeMutablePointer(to: &addr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                    accept(listenFD, saPtr, &len)
                }
            }
            if fd < 0 {
                if !isRunning { break }
                Thread.sleep(forTimeInterval: 0.2)
                continue
            }

            DispatchQueue.global(qos: .utility).async { [weak self] in
                self?.handleInboundConnection(fd)
            }
        }
    }

    private func handleInboundConnection(_ fd: Int32) {
        let conn = TCPConn(fd: fd)
        let key = Self.endpointKey(fd)

        connLock.lock()
        guard isRunning else {
            connLock.unlock()
            conn.close()
            return
        }
        inbound[key] = conn
        connLock.unlock()

        // Приветствие, чтобы удалённая сторона узнала нас
        let hello = SyncMessage(type: "hello",
                                deviceId: settings.deviceId,
                                deviceName: settings.deviceName,
                                port: Self.resolvedPort(settings.listenPort))
        if let data = try? JSONEncoder().encode(hello) {
            conn.send(data)
        }

        receiveLoop(conn)

        connLock.lock()
        inbound.removeValue(forKey: key)
        connLock.unlock()
        conn.close()
    }

    private func receiveLoop(_ conn: TCPConn) {
        let (host, port) = Self.endpointAddress(conn.fd)

        while isRunning {
            guard let header = conn.readExact(4) else { break }
            let length = header.reduce(Int32(0)) { ($0 << 8) | Int32($1) }
            guard length > 0, length <= Int32(Self.maxMessageSize) else { break }

            guard let payload = conn.readExact(Int(length)) else { break }
            processMessage(payload, remoteHost: host, remotePort: port)
        }
    }

    private func processMessage(_ payload: Data, remoteHost: String, remotePort: Int) {
        guard isRunning else { return }
        guard let message = try? JSONDecoder().decode(SyncMessage.self, from: payload) else { return }

        switch message.type.lowercased() {
        case "hello":
            if !message.deviceId.isEmpty, message.deviceId != settings.deviceId {
                // Пир подтвердил TCP-соединение — обновляем lastSeen и адрес.
                touchPeer(message.deviceId, name: message.deviceName,
                          host: remoteHost, port: remotePort)
            }

        case "entry":
            if let entry = message.entry {
                emitIncoming(entry)
            }

        case "historyrequest":
            // Пир запросил историю — отвечаем своим historyResponse.
            let entries = historyProvider?() ?? []
            let reply = SyncMessage(type: "historyResponse",
                                    deviceId: settings.deviceId,
                                    deviceName: settings.deviceName,
                                    entries: entries)
            broadcastRaw(reply)

        case "historyresponse":
            for entry in message.entries {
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

    // MARK: - Outbound TCP connections

    /// Ручное подключение к пиру по host:port (fallback, если broadcast не работает).
    func connectToPeerManually(host: String, port: Int) {
        let deviceId = "manual-\(host):\(port)"
        touchPeer(deviceId, name: "\(host):\(port)", host: host, port: port)
        ensureOutbound(deviceId: deviceId, host: host, port: port)
    }

    /// Подключиться к пиру с экспоненциальным backoff (1с → 30с), пока работает движок.
    private func ensureOutbound(deviceId: String, host: String, port: Int) {
        guard isRunning else { return }

        connLock.lock()
        guard outbound[deviceId] == nil else {
            connLock.unlock()
            return
        }
        connLock.unlock()

        DispatchQueue.global(qos: .utility).async { [weak self] in
            self?.outboundRetryLoop(deviceId: deviceId, host: host, port: port)
        }
    }

    private func outboundRetryLoop(deviceId: String, host: String, port: Int) {
        var attempt = 0
        while isRunning {
            do {
                try outboundConnect(deviceId: deviceId, host: host, port: port)
                return // успех — цикл завершён
            } catch {
                attempt += 1
                let delay = min(30.0, pow(2.0, Double(min(attempt, 5))))
                Thread.sleep(forTimeInterval: delay)
            }
        }
    }

    private func outboundConnect(deviceId: String, host: String, port: Int) throws {
        let fd = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard fd >= 0 else {
            throw PosixErr(errno)
        }

        var addr = Self.sockaddrIn(host: host, port: port)
        let connectResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                connect(fd, saPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard connectResult == 0 else {
            let err = errno
            close(fd)
            throw PosixErr(err)
        }

        var noDelay: Int32 = 1
        setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &noDelay,
                   socklen_t(MemoryLayout<Int32>.size))

        let conn = TCPConn(fd: fd)

        connLock.lock()
        guard isRunning else {
            connLock.unlock()
            conn.close()
            return
        }
        // Если параллельно появилось другое соединение — старое закрываем
        outbound[deviceId]?.close()
        outbound[deviceId] = conn
        connLock.unlock()

        // Приветствие + запрос истории
        let hello = SyncMessage(type: "hello",
                                deviceId: settings.deviceId,
                                deviceName: settings.deviceName,
                                port: Self.resolvedPort(settings.listenPort))
        if let data = try? JSONEncoder().encode(hello) {
            conn.send(data)
        }
        let historyRequest = SyncMessage(type: "historyRequest",
                                         deviceId: settings.deviceId,
                                         deviceName: settings.deviceName)
        if let data = try? JSONEncoder().encode(historyRequest) {
            conn.send(data)
        }

        receiveLoop(conn)

        connLock.lock()
        if outbound[deviceId] === conn {
            outbound.removeValue(forKey: deviceId)
        }
        connLock.unlock()
        conn.close()
    }

    // MARK: - Peers

    private func touchPeer(_ deviceId: String, name: String, host: String, port: Int) {
        let info = PeerInfo(deviceId: deviceId,
                            displayName: name.isEmpty ? deviceId : name,
                            host: host,
                            port: port)
        stateQueue.sync {
            peers[deviceId] = (info, Date())
        }
        publishPeers()
    }

    private func startPeerPruneTimer() {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            while let self, self.isRunning {
                Thread.sleep(forTimeInterval: 5)
                guard self.isRunning else { break }

                let now = Date()
                var removed = false
                self.stateQueue.sync {
                    for (id, entry) in self.peers {
                        if now.timeIntervalSince(entry.lastSeen) > Self.peerTimeout {
                            self.peers.removeValue(forKey: id)
                            removed = true
                        }
                    }
                }
                if removed {
                    self.publishPeers()
                }
            }
        }
    }

    private func publishPeers() {
        let list = stateQueue.sync { Array(peers.values.map { $0.info }) }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isRunning else { return }
            self.onPeersChanged?(list)
        }
    }

    // MARK: - Socket helpers

    private var isRunning: Bool {
        stateQueue.sync { running }
    }

    private static func resolvedPort(_ configured: Int) -> Int {
        configured > 0 && configured <= 65535 ? configured : defaultPort
    }

    private static func sockaddrIn(host: String, port: Int) -> sockaddr_in {
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(UInt16(port).bigEndian)

        // Разрешаем host в IPv4-адрес (inet_addr: supports numeric + hostname)
        let resolvedIP = inet_addr(host)
        if resolvedIP != in_addr_t(0xFFFFFFFF) {
            addr.sin_addr.s_addr = resolvedIP
        } else {
            addr.sin_addr.s_addr = INADDR_ANY
        }
        return addr
    }

    private static func sendUDP(_ fd: Int32, data: Data, to addr: sockaddr_in) {
        var dest = addr
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            _ = withUnsafePointer(to: &dest) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                    sendto(fd, base, data.count, 0, saPtr,
                          socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
    }

    /// Broadcast-адреса: 255.255.255.255 + directed broadcast каждой активной
    /// IPv4-подсети (чтобы работало за разными масками).
    private static func broadcastEndpoints(port: Int) -> [sockaddr_in] {
        var endpoints = [sockaddrIn(host: "255.255.255.255", port: port)]

        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return endpoints }
        defer { freeifaddrs(ifaddr) }

        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let current = ptr {
            defer { ptr = current.pointee.ifa_next }

            guard let addrPtr = current.pointee.ifa_addr,
                  addrPtr.pointee.sa_family == sa_family_t(AF_INET) else { continue }

            let sockaddr = addrPtr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0 }
            let ip = sockaddr.pointee.sin_addr
            guard let netPtr = current.pointee.ifa_netmask else { continue }
            let mask = netPtr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0 }

            var bcast = in_addr()
            withUnsafeBytes(of: ip) { ipBytes in
                var result: UInt32 = 0
                for i in 0..<4 {
                    result = (result << 8) | UInt32(ipBytes[i])
                }
                var maskValue: UInt32 = 0
                withUnsafeBytes(of: mask.pointee.sin_addr) { maskBytes in
                    for i in 0..<4 {
                        maskValue = (maskValue << 8) | UInt32(maskBytes[i])
                    }
                }
                let broadcastValue = result | ~maskValue
                withUnsafeMutableBytes(of: &bcast) { outBytes in
                    for i in 0..<4 {
                        outBytes[i] = UInt8((broadcastValue >> (8 * (3 - i))) & 0xFF)
                    }
                }
            }

            var endpoint = sockaddrIn(host: "0.0.0.0", port: port)
            endpoint.sin_addr = bcast
            endpoints.append(endpoint)
        }
        return endpoints
    }

    private static func endpointKey(_ fd: Int32) -> String {
        let (host, port) = endpointAddress(fd)
        return "\(host):\(port)"
    }

    private static func endpointAddress(_ fd: Int32) -> (String, Int) {
        var addr = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        var host = "unknown"
        var port = 0

        let result = withUnsafeMutablePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                getpeername(fd, saPtr, &len)
            }
        }
        if result == 0 {
            var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            if inet_ntop(AF_INET, &addr.sin_addr, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil {
                host = String(cString: buffer)
            }
            port = Int(UInt16(bigEndian: addr.sin_port))
        }
        return (host, port)
    }

    private static func localIPAddress() -> String {
        var address = "127.0.0.1"
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0 else { return address }
        defer { freeifaddrs(ifaddr) }

        var ptr: UnsafeMutablePointer<ifaddrs>? = ifaddr
        while let current = ptr {
            defer { ptr = current.pointee.ifa_next }

            guard let addrPtr = current.pointee.ifa_addr,
                  addrPtr.pointee.sa_family == sa_family_t(AF_INET),
                  let namePtr = current.pointee.ifa_name else { continue }

            let name = String(cString: namePtr)
            guard !name.hasPrefix("lo") else { continue } // пропускаем loopback

            let sockaddr = addrPtr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0 }
            var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            if inet_ntop(AF_INET, &sockaddr.pointee.sin_addr, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil {
                let ip = String(cString: buffer)
                if ip != "127.0.0.1" {
                    address = ip
                    break
                }
            }
        }
        return address
    }
}

// MARK: - PosixErr

/// Ошибка POSIX-кода с человекочитаемым сообщением.
private struct PosixErr: Error {
    let code: Int32
    init(_ code: Int32) { self.code = code }
    var message: String { String(cString: strerror(code)) }
}

// MARK: - TCPConn

/// Тонкая обёртка над TCP-сокета: сериализует записи (NSLock)
/// и предоставляет readExact для length-prefixed кадров.
private final class TCPConn {
    let fd: Int32
    private let writeLock = NSLock()
    private var closed = false

    init(fd: Int32) {
        self.fd = fd
    }

    func send(_ payload: Data) {
        writeLock.lock()
        defer { writeLock.unlock() }

        guard !closed else { return }

        var header = [UInt8](repeating: 0, count: 4)
        let length = UInt32(payload.count)
        header[0] = UInt8((length >> 24) & 0xFF)
        header[1] = UInt8((length >> 16) & 0xFF)
        header[2] = UInt8((length >> 8) & 0xFF)
        header[3] = UInt8(length & 0xFF)

        var all = header
        all.append(contentsOf: payload)

        let ok = all.withUnsafeBytes { raw in
            guard var base = raw.baseAddress else { return false }
            var remaining = all.count
            while remaining > 0 {
                let written = write(fd, base, remaining)
                if written <= 0 {
                    if errno == EINTR { continue }
                    return false
                }
                base = base.advanced(by: written)
                remaining -= written
            }
            return true
        }

        if !ok {
            close()
        }
    }

    /// Прочитать ровно count байт или вернуть nil (соединение закрыто/ошибка).
    func readExact(_ count: Int) -> Data? {
        var buffer = [UInt8](repeating: 0, count: count)
        var offset = 0
        while offset < count {
            let read = buffer.withUnsafeMutableBytes { raw -> ssize_t in
                guard let base = raw.baseAddress else { return -1 }
                return recv(fd, base.advanced(by: offset), count - offset, 0)
            }
            if read <= 0 {
                if read < 0, errno == EINTR { continue }
                return nil
            }
            offset += read
        }
        return Data(buffer)
    }

    func close() {
        writeLock.lock()
        if !closed {
            closed = true
            // shutdown разблокирует блокирующие recv в readExact
            shutdown(fd, SHUT_RDWR)
            Darwin.close(fd)
        }
        writeLock.unlock()
    }
}