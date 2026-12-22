import Foundation
import Combine

/// Настройки приложения. Хранятся в UserDefaults (аналог JSON-файла в JVM-версии).
final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()

    private enum Keys {
        static let maxHistoryEntries = "maxHistoryEntries"
        static let deviceName = "deviceName"
        static let syncEnabled = "syncEnabled"
        static let deviceId = "deviceId"
        static let autoStart = "autoStart"
    }

    private let defaults: UserDefaults

    /// Стабильный идентификатор этого устройства (как deviceId в JVM-версии).
    private(set) var deviceId: String

    /// Имя устройства, показывается другим устройствам.
    @Published var deviceName: String {
        didSet { defaults.set(deviceName, forKey: Keys.deviceName) }
    }

    /// Максимум записей в истории. 0 = безлимит.
    @Published var maxHistoryEntries: Int {
        didSet { defaults.set(maxHistoryEntries, forKey: Keys.maxHistoryEntries) }
    }

    /// Синхронизация включена.
    @Published var syncEnabled: Bool {
        didSet { defaults.set(syncEnabled, forKey: Keys.syncEnabled) }
    }

    @Published var autoStart: Bool {
        didSet { defaults.set(autoStart, forKey: Keys.autoStart) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Keys.maxHistoryEntries: 500,
            Keys.syncEnabled: true,
            Keys.autoStart: false,
        ])
        if defaults.string(forKey: Keys.deviceId) == nil {
            defaults.set(UUID().uuidString, forKey: Keys.deviceId)
        }
        self.deviceId = defaults.string(forKey: Keys.deviceId) ?? ""
        self.deviceName = defaults.string(forKey: Keys.deviceName) ?? Self.defaultDeviceName()
        self.maxHistoryEntries = defaults.integer(forKey: Keys.maxHistoryEntries)
        self.syncEnabled = defaults.bool(forKey: Keys.syncEnabled)
        self.autoStart = defaults.bool(forKey: Keys.autoStart)
    }

    static func defaultDeviceName() -> String {
        "Mac · \(ProcessInfo.processInfo.hostName)"
    }
}
