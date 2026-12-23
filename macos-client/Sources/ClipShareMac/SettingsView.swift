import SwiftUI

/// Диалог настроек.
struct SettingsView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var manualAddress: String = ""
    @State private var unlimitedHistory: Bool = false
    @State private var maxHistoryText: String = ""
    @State private var showDevicesList = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Настройки")
                .font(.title2.bold())

            Form {
                TextField("Имя устройства", text: appState.deviceNameBinding)
                    .textFieldStyle(.roundedBorder)

                HStack {
                    Text("Максимум записей в истории")
                    Spacer()
                    TextField("", text: $maxHistoryText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 80)
                        .multilineTextAlignment(.trailing)
                        .disabled(unlimitedHistory)
                        .onChange(of: maxHistoryText) { newValue in
                            // Обновляем настройку только если поле не заблокировано
                            if !unlimitedHistory, let num = Int(newValue), num >= 0 {
                                appState.settings.maxHistoryEntries = num
                            }
                        }
                }

                Toggle("Без лимита записей", isOn: $unlimitedHistory)
                    .onChange(of: unlimitedHistory) { newValue in
                        if newValue {
                            // Включаем безлимит — поле блокируется, значение не меняется
                            appState.settings.maxHistoryEntries = 0
                        } else {
                            // Выключаем безлимит — восстанавливаем значение из поля
                            if let num = Int(maxHistoryText), num > 0 {
                                appState.settings.maxHistoryEntries = num
                            } else {
                                appState.settings.maxHistoryEntries = 500
                            }
                        }
                    }

                Toggle("Синхронизация включена", isOn: appState.syncEnabledBinding)

                HStack {
                    TextField("Ручное подключение (host:port)", text: $manualAddress)
                        .textFieldStyle(.roundedBorder)
                    Button("Подключиться") {
                        connectManually()
                    }
                }

                // Локальный адрес и список устройств
                HStack {
                    Text("Локальный адрес:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(appState.localAddress)
                        .font(.system(.caption, design: .monospaced))
                    Button("Копировать") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(appState.localAddress, forType: .string)
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                }

                if !appState.peers.isEmpty {
                    Button(showDevicesList ? "Скрыть устройства" : "Показать устройства (\(appState.peers.count))") {
                        showDevicesList.toggle()
                    }
                    .font(.caption)

                    if showDevicesList {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(appState.peers, id: \.deviceId) { peer in
                                HStack {
                                    Text(peer.displayName)
                                        .font(.caption)
                                    Spacer()
                                    Text("\(peer.host):\(peer.port)")
                                        .font(.system(.caption2, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .padding(.leading)
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                Button("Готово") {
                    // Переименование записей в истории — только по кнопке «Готово»
                    appState.applyDeviceNameChange()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding()
        .frame(width: 420)
        .onAppear {
            unlimitedHistory = appState.settings.maxHistoryEntries == 0
            maxHistoryText = appState.settings.maxHistoryEntries > 0 ? String(appState.settings.maxHistoryEntries) : "500"
        }
    }

    private func connectManually() {
        // Ручное подключение к пиру по host:port (fallback, если mDNS не работает).
        guard let parsed = AddressParser.parse(manualAddress) else {
            appState.statusMessage = "Неверный адрес. Ожидается host:port"
            return
        }
        appState.statusMessage = "Подключение к \(parsed.host):\(parsed.port)…"
        // Используем тот же механизм, что и для mDNS-пиров: WS-клиент.
        syncEngineConnect(host: parsed.host, port: parsed.port)
    }

    private func syncEngineConnect(host: String, port: Int) {
        // SyncEngine.connectToPeer приватен; добавляем публичный метод.
        appState.sync.connectToPeerManually(host: host, port: port)
    }
}
