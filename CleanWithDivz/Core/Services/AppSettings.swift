import AppKit
import Foundation
import Observation
import ServiceManagement

enum AppearancePreference: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

/// User preferences, persisted in UserDefaults.
@MainActor
@Observable
final class AppSettings {
    private enum Key {
        static let appearance = "appearance"
        static let notifications = "notificationsEnabled"
        static let confirm = "confirmBeforeCleaning"
        static let trash = "moveToTrash"
        static let threshold = "largeFileThresholdMB"
        static let locations = "largeFileScanLocations"
        static let excluded = "excludedFolders"
        static let hidden = "includeHiddenFiles"
        static let skipRunning = "skipRunningAppCaches"
        static let diagnosticAge = "diagnosticReportAgeDays"
        static let tempAge = "tempFileAgeDays"
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored let home: URL

    var appearance: AppearancePreference {
        didSet { defaults.set(appearance.rawValue, forKey: Key.appearance); applyAppearance() }
    }
    var notificationsEnabled: Bool { didSet { defaults.set(notificationsEnabled, forKey: Key.notifications) } }
    var confirmBeforeCleaning: Bool { didSet { defaults.set(confirmBeforeCleaning, forKey: Key.confirm) } }
    var moveToTrash: Bool { didSet { defaults.set(moveToTrash, forKey: Key.trash) } }
    var largeFileThresholdMB: Int { didSet { defaults.set(largeFileThresholdMB, forKey: Key.threshold) } }
    var largeFileScanLocations: [String] { didSet { defaults.set(largeFileScanLocations, forKey: Key.locations) } }
    var excludedFolders: [String] { didSet { defaults.set(excludedFolders, forKey: Key.excluded) } }
    var includeHiddenFiles: Bool { didSet { defaults.set(includeHiddenFiles, forKey: Key.hidden) } }
    var skipRunningAppCaches: Bool { didSet { defaults.set(skipRunningAppCaches, forKey: Key.skipRunning) } }
    var diagnosticReportAgeDays: Int { didSet { defaults.set(diagnosticReportAgeDays, forKey: Key.diagnosticAge) } }
    var tempFileAgeDays: Int { didSet { defaults.set(tempFileAgeDays, forKey: Key.tempAge) } }
    var showMenuBarIcon: Bool { didSet { defaults.set(showMenuBarIcon, forKey: Self.showMenuBarIconKey) } }
    var openWindowAtLaunch: Bool { didSet { defaults.set(openWindowAtLaunch, forKey: AppLifecycle.openWindowAtLaunchKey) } }

    nonisolated static let showMenuBarIconKey = "showMenuBarIcon"

    private(set) var launchAtLogin: Bool
    private(set) var launchAtLoginMessage: String?

    init(defaults: UserDefaults = .standard, home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.defaults = defaults
        self.home = home
        appearance = AppearancePreference(rawValue: defaults.string(forKey: Key.appearance) ?? "") ?? .system
        notificationsEnabled = defaults.object(forKey: Key.notifications) as? Bool ?? false
        confirmBeforeCleaning = defaults.object(forKey: Key.confirm) as? Bool ?? true
        moveToTrash = defaults.object(forKey: Key.trash) as? Bool ?? true
        largeFileThresholdMB = defaults.object(forKey: Key.threshold) as? Int ?? 100
        largeFileScanLocations = defaults.stringArray(forKey: Key.locations) ?? [home.path]
        excludedFolders = defaults.stringArray(forKey: Key.excluded)
            ?? [home.appendingPathComponent("Library").path, home.appendingPathComponent(".Trash").path]
        includeHiddenFiles = defaults.object(forKey: Key.hidden) as? Bool ?? false
        skipRunningAppCaches = defaults.object(forKey: Key.skipRunning) as? Bool ?? true
        diagnosticReportAgeDays = defaults.object(forKey: Key.diagnosticAge) as? Int ?? 7
        tempFileAgeDays = defaults.object(forKey: Key.tempAge) as? Int ?? 3
        showMenuBarIcon = defaults.object(forKey: Self.showMenuBarIconKey) as? Bool ?? true
        openWindowAtLaunch = defaults.object(forKey: AppLifecycle.openWindowAtLaunchKey) as? Bool ?? false
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    var largeFileThresholdBytes: Int64 { Int64(max(largeFileThresholdMB, 1)) * 1_000_000 }
    var scanLocationURLs: [URL] { largeFileScanLocations.map { URL(fileURLWithPath: $0, isDirectory: true) } }
    var excludedURLs: [URL] { excludedFolders.map { URL(fileURLWithPath: $0, isDirectory: true) } }

    func applyAppearance() {
        switch appearance {
        case .system: NSApplication.shared.appearance = nil
        case .light: NSApplication.shared.appearance = NSAppearance(named: .aqua)
        case .dark: NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
        }
    }

    func addScanLocations(_ urls: [URL]) {
        for url in urls where !largeFileScanLocations.contains(url.path) { largeFileScanLocations.append(url.path) }
    }

    func removeScanLocation(_ path: String) { largeFileScanLocations.removeAll { $0 == path } }

    func addExcludedFolders(_ urls: [URL]) {
        for url in urls where !excludedFolders.contains(url.path) { excludedFolders.append(url.path) }
    }

    func removeExcludedFolder(_ path: String) { excludedFolders.removeAll { $0 == path } }

    func resetScanLocations() {
        largeFileScanLocations = [home.path]
        excludedFolders = [home.appendingPathComponent("Library").path, home.appendingPathComponent(".Trash").path]
    }

    /// Uses the supported ServiceManagement API; macOS may ask the user to approve it in Login Items.
    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            launchAtLoginMessage = SMAppService.mainApp.status == .requiresApproval
                ? "Approve CleanWithDivz in System Settings › General › Login Items." : nil
        } catch {
            launchAtLoginMessage = error.localizedDescription
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
