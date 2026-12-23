import SwiftUI
import AppKit

/// Диалог настроек.
struct SettingsView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var manualAddress: String = ""
    @State private var unlimitedHistory: Bool = false
    @State private var maxHistoryText: String = ""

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

                // Адрес этого устройства (хост:порт) — для ручного подключения с других устройств.
                if let address = appState.localAddress {
                    HStack {
                        Text("Адрес этого устройства")
                        Spacer()
                        Text(address)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(address, forType: .string)
                        } label: {
                            Image(systemName: "doc.on.doc")
                        }
                        .buttonStyle(.borderless)
                        .help("Скопировать адрес")
                    }
                }

                HStack {
                    TextField("Ручное подключение (host:port)", text: $manualAddress)
                        .textFieldStyle(.roundedBorder)
                    Button("Подключиться") {
                        connectManually()
                    }
                }

                // Автообнаруженные устройства (mDNS) — с возможностью отключиться.
                if !appState.peers.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Обнаруженные устройства (\(appState.peers.count))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ForEach(appState.peers) { peer in
                            HStack {
                                Image(systemName: "desktopcomputer")
                                    .foregroundStyle(.secondary)
                                Text(peer.displayName)
                                if peer.port > 0 {
                                    Text("\(peer.host):\(peer.port)")
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                        .textSelection(.enabled)
                                }
                                Spacer()
                                Button {
                                    appState.sync.disconnectPeer(deviceId: peer.deviceId)
                                } label: {
                                    Image(systemName: "xmark.circle")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.borderless)
                                .help("Отключиться от этого устройства")
                            }
                        }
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
        appState.sync.connectToPeerManually(host: parsed.host, port: parsed.port)
    }
}
