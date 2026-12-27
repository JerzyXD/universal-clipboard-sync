import Foundation
import Combine
import AppKit
import SwiftUI

/// Глобальное состояние приложения: история,*piеры*, поиск.
@MainActor
final class AppState: ObservableObject {
    @Published var history: [ClipEntry] = []
    @Published var peers: [PeerInfo] = []
    @Published var searchText: String = ""
    @Published var statusMessage: String = ""
    @Published var localAddress: String = "сервер не запущен"

    let store: ClipHistoryStore
    let clipboard: ClipboardMonitor
    let sync: SyncEngine
    let settings = SettingsStore.shared

    private var cancellables = Set<AnyCancellable>()
    private let syncQueue = DispatchQueue(label: "com.clipshare.app", qos: .userInitiated)
    private var settingsCancellable: AnyCancellable?

    init() {
        // База данных: ~/Library/Application Support/ClipShare/history.db
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("ClipShare", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)

        store = try! ClipHistoryStore(path: dir.appendingPathComponent("history.db").path)
        clipboard = ClipboardMonitor()
        sync = SyncEngine(settings: settings)

        clipboard.onNewText = { [weak self] text in
            self?.handleLocalClipboard(text)
        }
        sync.onIncomingEntry = { [weak self] entry in
            self?.handleIncoming(entry)
        }
        sync.onPeersChanged = { [weak self] peers in
            Task { @MainActor in
                self?.peers = peers
                self?.localAddress = self?.sync.localAddress ?? "сервер не запущен"
            }
        }
        sync.onError = { [weak self] message in
            Task { @MainActor in self?.statusMessage = message }
        }

        // Провайдер истории для ответа на historyRequest от пиров
        sync.historyProvider = { [weak self] in
            guard let self else { return [] }
            let limit = self.settings.maxHistoryEntries > 0 ? self.settings.maxHistoryEntries : 200
            return self.store.search("", limit: limit)
        }

        // Реагируем на смену настроек (только на изменения, не на начальное значение).
        settingsCancellable = settings.$syncEnabled
            .removeDuplicates()
            .dropFirst() // пропускаем начальное значение — start() вызывается явно из start()
            .sink { [weak self] enabled in
                guard let self else { return }
                if enabled { self.sync.start() } else { self.sync.stop() }
            }

        let maxHistoryCancellable = settings.$maxHistoryEntries
            .removeDuplicates()
            .debounce(for: .milliseconds(300), scheduler: DispatchQueue.main)
            .sink { [weak self] limit in
                guard let self else { return }
                self.syncQueue.async {
                    self.store.trimToLimit(limit)
                    Task { @MainActor in self.reloadHistory() }
                }
            }
        
        // Сохраняем обе отписки
        cancellables.insert(settingsCancellable!)
        cancellables.insert(maxHistoryCancellable)
    }

    /// Применить смену имени устройства (вызывается по кнопке «Готово» в настройках):
    /// переименовывает все свои записи в истории и обновляет список.
    func applyDeviceNameChange() {
        let trimmed = settings.deviceName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        syncQueue.async { [weak self] in
            guard let self else { return }
            self.store.renameDevice(deviceId: self.settings.deviceId, to: trimmed)
            Task { @MainActor in self.reloadHistory() }
        }
    }

    func start() {
        reloadHistory()
        if settings.syncEnabled {
            sync.start()
        }
        clipboard.start()
    }

    func stop() {
        clipboard.stop()
        sync.stop()
    }

    // MARK: - Clipboard events

    private func handleLocalClipboard(_ text: String) {
        let entry = ClipEntry(
            contentType: .text,
            text: text,
            sourceDeviceId: settings.deviceId,
            sourceDeviceName: settings.deviceName,
            createdAt: Int64(Date().timeIntervalSince1970 * 1000),
            contentHash: Hashing.sha256Hex(text)
        )
        syncQueue.async { [weak self] in
            guard let self else { return }
            if self.store.addEntry(entry) != nil {
                self.sync.broadcast(entry)
                Task { @MainActor in self.reloadHistory() }
            }
        }
    }

    private func handleIncoming(_ entry: ClipEntry) {
        syncQueue.async { [weak self] in
            guard let self else { return }
            if self.store.addEntry(entry) != nil {
                Task { @MainActor in self.reloadHistory() }
            }
        }
    }

    // MARK: - History actions

    func reloadHistory() {
        history = store.search(searchText, limit: settings.maxHistoryEntries > 0 ? settings.maxHistoryEntries : 200)
    }

    func delete(_ entry: ClipEntry) {
        syncQueue.async { [weak self] in
            guard let self else { return }
            self.store.delete(id: entry.id)
            Task { @MainActor in self.reloadHistory() }
        }
    }

    func togglePin(_ entry: ClipEntry) {
        syncQueue.async { [weak self] in
            guard let self else { return }
            self.store.setPinned(id: entry.id, pinned: !entry.pinned)
            Task { @MainActor in self.reloadHistory() }
        }
    }

    /// Копировать запись в системный буфер (эхо подавится монитором).
    func copyToClipboard(_ entry: ClipEntry) {
        if let text = entry.text {
            clipboard.copyToClipboard(text)
        }
    }

    /// Применить смену порта прослушивания: перезапустить синхронизацию,
    /// если она активна.
    func applyListenPortChange() {
        let wasRunning = sync.currentListenPort > 0
        if wasRunning {
            sync.stop()
        }
        if settings.syncEnabled {
            sync.start()
        }
    }

    // MARK: - Settings bindings (для SwiftUI Form)

    var deviceNameBinding: Binding<String> {
        Binding(get: { self.settings.deviceName }, set: { self.settings.deviceName = $0 })
    }

    var maxHistoryBinding: Binding<Int> {
        Binding(get: { self.settings.maxHistoryEntries }, set: { self.settings.maxHistoryEntries = $0 })
    }

    var syncEnabledBinding: Binding<Bool> {
        Binding(get: { self.settings.syncEnabled }, set: { self.settings.syncEnabled = $0 })
    }
}
