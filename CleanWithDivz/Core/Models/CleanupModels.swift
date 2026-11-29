import Foundation

// MARK: - Junk

enum JunkCategory: String, CaseIterable, Identifiable, Codable, Sendable {
    case appCaches, browserCaches, tempFiles, userLogs, diagnosticReports, developerJunk

    var id: String { rawValue }

    var title: String {
        switch self {
        case .appCaches: "Application Caches"
        case .browserCaches: "Browser Caches"
        case .tempFiles: "Temporary Files"
        case .userLogs: "User Logs"
        case .diagnosticReports: "Diagnostic Reports"
        case .developerJunk: "Xcode Junk"
        }
    }

    var symbol: String {
        switch self {
        case .appCaches: "shippingbox.fill"
        case .browserCaches: "safari.fill"
        case .tempFiles: "clock.arrow.circlepath"
        case .userLogs: "list.bullet.rectangle.fill"
        case .diagnosticReports: "stethoscope"
        case .developerJunk: "hammer.fill"
        }
    }

    var explanation: String {
        switch self {
        case .appCaches: "Data apps store to speed things up. Apps rebuild caches automatically when needed."
        case .browserCaches: "Downloaded web content kept by browsers. History, bookmarks, passwords and cookies are not touched."
        case .tempFiles: "Leftover temporary items that haven't been modified recently."
        case .userLogs: "Activity logs written by apps in ~/Library/Logs."
        case .diagnosticReports: "Old crash and hang reports. Recent reports are kept."
        case .developerJunk: "Xcode DerivedData and simulator caches. Xcode regenerates them on the next build."
        }
    }
}

struct JunkItem: Identifiable, Hashable, Sendable {
    var id: URL { url }
    let url: URL
    let name: String
    let category: JunkCategory
    let size: Int64
    let fileCount: Int
    let modified: Date?
    let isInUse: Bool

    var location: String { url.parentDisplayPath }
    var sortDate: Date { modified ?? .distantPast }
    var categoryTitle: String { category.title }
}

// MARK: - Large files

struct LargeFile: Identifiable, Hashable, Sendable {
    var id: URL { url }
    let url: URL
    let name: String
    let kind: FileKind
    let size: Int64
    let modified: Date?
    let isPackage: Bool

    var location: String { url.parentDisplayPath }
    var sortDate: Date { modified ?? .distantPast }
    var kindTitle: String { kind.title }
}

// MARK: - Applications

struct InstalledApp: Identifiable, Hashable, Sendable {
    var id: String { url.path }
    let url: URL
    let name: String
    let bundleID: String?
    let version: String?
    let developer: String?
    let teamID: String?
    var size: Int64
    let installDate: Date?
    let lastOpened: Date?
    let isAppStore: Bool
    let isSystemProtected: Bool
    let requiresAdmin: Bool
    let appGroups: [String]

    var sortInstallDate: Date { installDate ?? .distantPast }
}

enum AssociatedFileKind: String, CaseIterable, Identifiable, Sendable {
    case applicationSupport, caches, preferences, containers, groupContainers, logs, savedState, webData, launchAgents, scripts

    var id: String { rawValue }

    var title: String {
        switch self {
        case .applicationSupport: "Application Support"
        case .caches: "Caches"
        case .preferences: "Preferences"
        case .containers: "Containers"
        case .groupContainers: "Group Containers"
        case .logs: "Logs"
        case .savedState: "Saved State"
        case .webData: "Web Data & Cookies"
        case .launchAgents: "Launch Agents"
        case .scripts: "Application Scripts"
        }
    }

    var symbol: String {
        switch self {
        case .applicationSupport: "folder.fill"
        case .caches: "shippingbox.fill"
        case .preferences: "slider.horizontal.3"
        case .containers: "cube.box.fill"
        case .groupContainers: "square.stack.3d.up.fill"
        case .logs: "list.bullet.rectangle.fill"
        case .savedState: "macwindow"
        case .webData: "globe"
        case .launchAgents: "bolt.fill"
        case .scripts: "applescript.fill"
        }
    }
}

struct AssociatedFile: Identifiable, Hashable, Sendable {
    var id: URL { url }
    let url: URL
    let kind: AssociatedFileKind
    let size: Int64
    let reason: String
    /// Another installed app claims the same data — never selected by default.
    let isShared: Bool
}

// MARK: - Removal

enum RemovalMode: String, Codable, Sendable {
    case trash, permanent
}

struct RemovalTarget: Sendable, Hashable {
    let url: URL
    let size: Int64
}

struct RemovedItem: Sendable, Hashable {
    let url: URL
    let trashURL: URL?
    let size: Int64
}

struct FailedRemoval: Sendable, Hashable, Identifiable {
    var id: URL { url }
    let url: URL
    var reason: String
    let isPermissionError: Bool
}

struct RemovalOutcome: Sendable, Hashable {
    var mode: RemovalMode
    var removed: [RemovedItem] = []
    var failed: [FailedRemoval] = []

    var bytesRecovered: Int64 { removed.reduce(0) { $0 + $1.size } }
}

// MARK: - History

enum CleanupSource: String, Codable, Sendable, CaseIterable {
    case smartScan, systemJunk, largeFiles, uninstaller

    var title: String {
        switch self {
        case .smartScan: "Smart Scan"
        case .systemJunk: "System Junk"
        case .largeFiles: "Large Files"
        case .uninstaller: "Uninstaller"
        }
    }

    var symbol: String {
        switch self {
        case .smartScan: SidebarItem.smartScan.symbol
        case .systemJunk: SidebarItem.systemJunk.symbol
        case .largeFiles: SidebarItem.largeFiles.symbol
        case .uninstaller: SidebarItem.uninstaller.symbol
        }
    }
}

struct CleanupRecord: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    let date: Date
    let source: CleanupSource
    let summary: String
    let itemCount: Int
    let failedCount: Int
    let bytes: Int64
    let mode: RemovalMode
}
