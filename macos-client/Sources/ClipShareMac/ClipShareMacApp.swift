import SwiftUI
import AppKit
import ServiceManagement

/// Точка входа: меню-бар + главное окно.
@main
struct ClipShareMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var appState = AppState()

    var body: some Scene {
        Window("Universal Clipboard Sync", id: "main") {
            MainView()
                .environmentObject(appState)
                .onAppear { appState.start() }
        }
        .defaultSize(width: 720, height: 560)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }

        MenuBarExtra {
            MenuBarView()
                .environmentObject(appState)
        } label: {
            Image(systemName: appState.peers.isEmpty ? "doc.on.clipboard" : "doc.on.clipboard.fill")
        }
    }
}

/// делегат приложения: автозапуск, поведение при закрытии окна.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Скрываем в Dock только если пользователь выберет "скрыть иконку в доке".
        // По умолчанию — обычное окно + меню-бар.
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false // остаёмся в меню-баре
    }
}

/// Выпадающее меню в строке меню.
struct MenuBarView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Section("ClipShare") {
            Button("Открыть окно…") {
                openWindow(id: "main")
                NSApplication.shared.activate(ignoringOtherApps: true)
            }
            Button("Обновить историю") {
                appState.reloadHistory()
            }
            Divider()
            Text("Устройств в сети: \(appState.peers.count)")
            ForEach(appState.peers) { peer in
                Text("  • \(peer.displayName)")
            }
            if let address = appState.localAddress {
                Divider()
                Text("Это устройство: \(address)")
            }
            Divider()
            Button("Выход") {
                NSApplication.shared.terminate(nil)
            }
        }
    }
}
