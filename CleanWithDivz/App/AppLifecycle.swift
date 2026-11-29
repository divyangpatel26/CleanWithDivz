import AppKit
import SwiftUI

/// Menu-bar-first lifecycle:
/// * Quitting from the Dock or with ⌘Q closes the windows and hides the Dock icon; the app keeps running
///   in the menu bar.
/// * Only "Quit" in the menu bar dashboard (or logout/shutdown) really terminates the app.
/// * The Dock icon is shown only while a main or Settings window is open.
/// * At launch the app starts in the menu bar without opening its window (configurable).
@MainActor
final class AppLifecycle {
    static let shared = AppLifecycle()

    static let openWindowAtLaunchKey = "openWindowAtLaunch"

    /// Registered by the menu bar label, which stays alive for the app's whole lifetime.
    var openMainWindow: (() -> Void)?
    private(set) var terminationAllowed = false
    private var observers: [NSObjectProtocol] = []

    private var menuBarIconVisible: Bool {
        UserDefaults.standard.object(forKey: AppSettings.showMenuBarIconKey) as? Bool ?? true
    }

    var opensWindowAtLaunch: Bool {
        // Without a menu bar icon there would be nothing on screen, so the window always opens.
        !menuBarIconVisible || (UserDefaults.standard.object(forKey: Self.openWindowAtLaunchKey) as? Bool ?? false)
    }

    // MARK: Launch

    func willFinishLaunching() {
        if !opensWindowAtLaunch { NSApp.setActivationPolicy(.accessory) }
        let center = NotificationCenter.default
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didBecomeMainNotification,
                     NSWindow.willCloseNotification, NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleActivationPolicyUpdate() }
            })
        }
        // Logout, restart and shutdown must always be able to quit the app.
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willPowerOffNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.terminationAllowed = true }
            })
    }

    func didFinishLaunching() {
        guard !opensWindowAtLaunch else { return }
        // SwiftUI opens the main window automatically on macOS 14; close it before it's noticed.
        for window in appWindows() { window.close() }
        NSApp.setActivationPolicy(.accessory)
    }

    // MARK: Quit handling

    func shouldTerminate() -> NSApplication.TerminateReply {
        if terminationAllowed || !menuBarIconVisible || isSystemShutdownQuit() { return .terminateNow }
        moveToMenuBar()
        return .terminateCancel
    }

    /// Really quits the app (the menu bar dashboard's Quit button).
    func quit() {
        terminationAllowed = true
        NSApp.terminate(nil)
    }

    /// Closes all windows and removes the Dock icon, leaving the menu bar icon.
    func moveToMenuBar() {
        for window in appWindows() { window.close() }
        NSApp.setActivationPolicy(.accessory)
    }

    /// Opens (or brings back) the main window and shows the Dock icon.
    func showMainWindow() {
        NSApp.setActivationPolicy(.regular)
        if let openMainWindow {
            openMainWindow()
        } else {
            appWindows().first?.makeKeyAndOrderFront(nil)
        }
        NSApp.activate()
    }

    // MARK: Dock icon

    private func scheduleActivationPolicyUpdate() {
        // Window close notifications fire before the window is actually gone.
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.updateActivationPolicy() }
        }
    }

    func updateActivationPolicy() {
        guard !terminationAllowed else { return }
        let hasWindow = appWindows().contains { $0.isVisible || $0.isMiniaturized }
        let desired: NSApplication.ActivationPolicy = hasWindow ? .regular : .accessory
        guard NSApp.activationPolicy() != desired else { return }
        NSApp.setActivationPolicy(desired)
        if desired == .regular { NSApp.activate() }
    }

    /// The main and Settings windows; excludes the menu bar panel and other helper windows.
    private func appWindows() -> [NSWindow] {
        NSApp.windows.filter { window in
            !(window is NSPanel) && window.styleMask.contains(.titled) && window.canBecomeMain
                && window.className != "NSStatusBarWindow"
        }
    }

    private func isSystemShutdownQuit() -> Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              event.eventClass == kCoreEventClass, event.eventID == kAEQuitApplication,
              let reason = event.attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason))?.typeCodeValue else { return false }
        let systemReasons: [OSType] = [OSType(kAELogOut), OSType(kAEReallyLogOut), OSType(kAEShowRestartDialog),
                                       OSType(kAEShowShutdownDialog), OSType(kAERestart), OSType(kAEShutDown)]
        return systemReasons.contains(reason)
    }
}
