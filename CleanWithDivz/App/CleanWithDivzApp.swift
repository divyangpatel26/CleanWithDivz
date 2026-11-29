import SwiftUI

@main
struct CleanWithDivzApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var appState = AppState()

    var body: some Scene {
        Window("CleanWithDivz", id: "main") {
            ContentView()
                .environment(appState)
                .environment(appState.settings)
                .frame(minWidth: 1080, minHeight: 700)
                .onAppear { appState.settings.applyAppearance() }
        }
        .defaultSize(width: 1240, height: 800)
        .windowToolbarStyle(.unified(showsTitle: true))
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .appTermination) {
                Button("Close to Menu Bar") { AppLifecycle.shared.moveToMenuBar() }
                    .keyboardShortcut("q", modifiers: .command)
                Button("Quit CleanWithDivz Completely") { AppLifecycle.shared.quit() }
                    .keyboardShortcut("q", modifiers: [.command, .option])
            }
            CommandMenu("Scan") {
                Button("Run Smart Scan") {
                    appState.select(.smartScan)
                    appState.smartScan.start()
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(appState.smartScan.isScanning)
                Divider()
                ForEach(SidebarItem.allCases) { item in
                    Button(item.title) { appState.select(item) }
                        .keyboardShortcut(item.shortcut, modifiers: .command)
                }
            }
        }

        Settings {
            SettingsView()
                .environment(appState)
                .environment(appState.settings)
        }

        MenuBarExtra(isInserted: Binding(
            get: { appState.settings.showMenuBarIcon },
            set: { appState.settings.showMenuBarIcon = $0 }
        )) {
            MenuBarDashboardView()
                .environment(appState)
                .environment(appState.settings)
        } label: {
            MenuBarLabel()
        }
        .menuBarExtraStyle(.window)
    }
}

/// The menu bar icon. It lives as long as the app, so it registers how to reopen the main window.
private struct MenuBarLabel: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Image(systemName: "sparkles")
            .accessibilityLabel("CleanWithDivz")
            .onAppear {
                AppLifecycle.shared.openMainWindow = { openWindow(id: "main") }
            }
    }
}
