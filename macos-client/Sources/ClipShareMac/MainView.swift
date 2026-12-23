import SwiftUI
import AppKit

/// Главное окно: поиск, список истории, индикатор пиров, настройки.
struct MainView: View {
    @EnvironmentObject private var appState: AppState
    @State private var showSettings = false
    @State private var showDevicesList = false

    var body: some View {
        VStack(spacing: 0) {
            // Верхняя панель
            HStack {
                Text("Universal Clipboard Sync")
                    .font(.headline)
                Spacer()
                LocalAddressBadge(address: appState.localAddress)
                PeersIndicator(peers: appState.peers)
                Button {
                    showDevicesList = true
                } label: {
                    Image(systemName: "desktopcomputer")
                }
                .buttonStyle(.borderless)
                .help("Доступные устройства")
                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                }
                .buttonStyle(.borderless)
                .help("Настройки")
            }
            .padding()

            Divider()

            // Поиск
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Поиск по истории…", text: $appState.searchText)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: appState.searchText) { _ in
                        appState.reloadHistory()
                    }
                if !appState.searchText.isEmpty {
                    Button {
                        appState.searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)

            Divider()

            // Список истории
            if appState.history.isEmpty {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 40))
                        .foregroundStyle(.tertiary)
                    Text(appState.searchText.isEmpty
                         ? "История буфера обмена пуста.\nСкопируйте что-нибудь, чтобы начать!"
                         : "Ничего не найдено по «\(appState.searchText)»")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(appState.history) { entry in
                            ClipEntryRow(entry: entry)
                        }
                    }
                    .padding(8)
                }
            }

            if !appState.statusMessage.isEmpty {
                Text(appState.statusMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.horizontal)
                    .padding(.bottom, 4)
            }
        }
        .frame(minWidth: 560, minHeight: 420)
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environmentObject(appState)
        }
        .sheet(isPresented: $showDevicesList) {
            DevicesListView()
                .environmentObject(appState)
        }
    }
}

/// Индикатор обнаруженных пиров.
struct PeersIndicator: View {
    let peers: [PeerInfo]

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: peers.isEmpty ? "circle" : "arrow.triangle.2.circlepath")
                .foregroundStyle(peers.isEmpty ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.green))
            Text(peers.isEmpty ? "Оффлайн" : peers.map(\.displayName).joined(separator: ", "))
                .font(.caption)
                .foregroundStyle(peers.isEmpty ? .secondary : .primary)
                .lineLimit(1)
        }
        .help(peers.isEmpty ? "Нет подключённых устройств" : "Устройств в сети: \(peers.count)")
    }
}

/// Бейдж с адресом этого устройства (хост:порт) и кнопкой копирования.
struct LocalAddressBadge: View {
    let address: String?
    @State private var copied = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "network")
                .foregroundStyle(address == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.accentColor))
            Text(address ?? "оффлайн")
                .font(.caption.monospaced())
                .foregroundStyle(address == nil ? .secondary : .primary)
                .textSelection(.enabled)
            Button {
                copyAddress()
            } label: {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .foregroundStyle(copied ? .green : .secondary)
            }
            .buttonStyle(.borderless)
            .disabled(address == nil)
        }
        .help(address == nil
              ? "Синхронизация выключена — адрес недоступен"
              : "Адрес этого устройства для ручного подключения: \(address ?? "")")
    }

    private func copyAddress() {
        guard let address else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(address, forType: .string)
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
    }
}

/// Строка записи в истории.
struct ClipEntryRow: View {
    let entry: ClipEntry
    @EnvironmentObject private var appState: AppState

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.text?.prefix(200).description ?? "[Image]")
                    .lineLimit(2)
                    .textSelection(.enabled)
                HStack(spacing: 6) {
                    Text(entry.sourceDeviceName)
                    Text("·")
                    Text(formatTimestamp(entry.createdAt))
                    if entry.pinned {
                        Image(systemName: "star.fill")
                            .foregroundStyle(.yellow)
                            .help("Закреплено")
                    }
                    ForEach(entry.tags, id: \.self) { tag in
                        Text(tag)
                            .font(.caption2)
                            .padding(.horizontal, 4)
                            .background(Capsule().fill(.quaternary))
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                appState.copyToClipboard(entry)
            } label: {
                Image(systemName: "doc.on.doc")
            }
            .buttonStyle(.borderless)
            .help("Копировать в буфер")

            Button {
                appState.togglePin(entry)
            } label: {
                Image(systemName: entry.pinned ? "star.fill" : "star")
                    .foregroundStyle(entry.pinned ? .yellow : .secondary)
            }
            .buttonStyle(.borderless)
            .help(entry.pinned ? "Открепить" : "Закрепить")

            Button(role: .destructive) {
                appState.delete(entry)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .help("Удалить")
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
        .contextMenu {
            Button("Копировать") { appState.copyToClipboard(entry) }
            Button(entry.pinned ? "Открепить" : "Закрепить") { appState.togglePin(entry) }
            Divider()
            Button("Удалить", role: .destructive) { appState.delete(entry) }
        }
    }
}

private func formatTimestamp(_ millis: Int64) -> String {
    let date = Date(timeIntervalSince1970: TimeInterval(millis) / 1000)
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
    return formatter.string(from: date)
}
