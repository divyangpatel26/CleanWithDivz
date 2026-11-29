import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated { AppLifecycle.shared.willFinishLaunching() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated { AppLifecycle.shared.didFinishLaunching() }
    }

    /// With the menu bar icon enabled the app keeps running after its window closes; otherwise it quits.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !(UserDefaults.standard.object(forKey: AppSettings.showMenuBarIconKey) as? Bool ?? true)
    }

    /// Quit from the Dock or ⌘Q hides the app to the menu bar; only the menu bar's Quit really quits.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated { AppLifecycle.shared.shouldTerminate() }
    }

    /// Opening the app again (Finder, Spotlight, Dock) while it runs in the menu bar shows the window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { MainActor.assumeIsolated { AppLifecycle.shared.showMainWindow() } }
        return true
    }
}
