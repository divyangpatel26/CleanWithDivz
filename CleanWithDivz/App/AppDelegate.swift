import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// With the menu bar icon enabled the app keeps running (like other menu bar utilities) after its
    /// window closes; otherwise closing the window quits it.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !(UserDefaults.standard.object(forKey: AppSettings.showMenuBarIconKey) as? Bool ?? true)
    }
}
