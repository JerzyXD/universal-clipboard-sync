import SwiftUI

/// Список доступных устройств в сети для подключения.
struct DevicesListView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var manualAddress: String = ""
    @State private var statusMessage: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Доступные устройства")
                .font(.title2.bold())

            if appState.peers.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "desktopcomputer")
                        .font(.system(size: 48))
                        .foregroundStyle(.tertiary)
                    Text("Устройства не обнаружены")
                        .foregroundStyle(.secondary)
                    Text("Убедитесь, что синхронизация включена\nна других устройствах")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(appState.peers) { peer in
                            DeviceRow(peer: peer)
                        }
                    }
                }
            }

            Divider()

            // Ручное подключение
            VStack(alignment: .leading, spacing: 8) {
                Text("Ручное подключение")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    TextField("host:port или ws://host:port", text: $manualAddress)
                        .textFieldStyle(.roundedBorder)
                    Button("Подключиться") {
                        connectManually()
                    }
                    .disabled(manualAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if !statusMessage.isEmpty {
                    Text(statusMessage)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            HStack {
                Spacer()
                Button("Закрыть") {
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding()
        .frame(minWidth: 480, minHeight: 360)
    }

    private func connectManually() {
        guard let parsed = AddressParser.parse(manualAddress) else {
            statusMessage = "Неверный адрес. Ожидается host:port"
            return
        }
        statusMessage = ""
        appState.sync.connectToPeerManually(host: parsed.host, port: parsed.port)
        dismiss()
    }
}

/// Строка устройства в списке.
struct DeviceRow: View {
    let peer: PeerInfo
    @EnvironmentObject private var appState: AppState
    @State private var isHovering = false

    var body: some View {
        HStack {
            Image(systemName: "desktopcomputer")
                .foregroundStyle(.blue)
                .font(.title2)
            
            VStack(alignment: .leading, spacing: 2) {
                Text(peer.displayName)
                    .font(.body)
                if peer.port > 0 {
                    Text("\(peer.host):\(peer.port)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
            }
            
            Spacer()
            
            Button {
                appState.sync.disconnectPeer(deviceId: peer.deviceId)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(isHovering ? .red : .secondary)
            }
            .buttonStyle(.borderless)
            .help("Отключиться от этого устройства")
            .onHover { hovering in
                isHovering = hovering
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
    }
}