import AppKit

/// Монитор системного буфера обмена (NSPasteboard).
///
/// JVM-версия опрашивает буфер через AWT Toolkit; здесь — нативный
/// NSPasteboard.changeCount с тем же интервалом опроса (500 мс).
/// Дополнительно использует changeCount-уведомления, если доступны.
final class ClipboardMonitor {
    /// Вызывается при обнаружении новой записи. Работает на фоне.
    var onNewText: ((String) -> Void)?

    private let pasteboard = NSPasteboard.general
    private var lastHash: String = ""
    private var timer: DispatchSourceTimer?
    private let queue = DispatchQueue(label: "com.clipshare.clipboard", qos: .utility)
    private let lock = NSLock()

    /// Запустить мониторинг.
    /// - Parameter pollInterval: интервал опроса в секундах (по умолчанию 0.5).
    func start(pollInterval: TimeInterval = 0.5) {
        stop()
        // Захватить текущее состояние, чтобы не импортировать старое при старте.
        lastHash = currentTextHash()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: pollInterval)
        timer.setEventHandler { [weak self] in
            self?.checkClipboard()
        }
        timer.resume()
        self.timer = timer
    }

    func stop() {
        timer?.cancel()
        timer = nil
    }

    /// Скопировать текст в системный буфер (с подавлением эха в мониторинг).
    func copyToClipboard(_ text: String) {
        lock.lock()
        lastHash = Hashing.sha256Hex(text) // подавить эхо своей же записи
        lock.unlock()
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    private func currentTextHash() -> String {
        lock.lock()
        defer { lock.unlock() }
        guard let text = pasteboard.string(forType: .string), !text.isEmpty else { return "" }
        return Hashing.sha256Hex(text)
    }

    private func checkClipboard() {
        lock.lock()
        let text = pasteboard.string(forType: .string)
        lock.unlock()
        
        guard let text, !text.isEmpty else { return }
        let hash = Hashing.sha256Hex(text)
        
        lock.lock()
        let changed = hash != lastHash
        if changed { lastHash = hash }
        lock.unlock()
        guard changed else { return }
        onNewText?(text)
    }
}
