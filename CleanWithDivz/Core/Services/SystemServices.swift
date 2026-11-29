import AppKit
import Foundation
import Observation
import UserNotifications

/// Detects and explains macOS privacy permissions. Never attempts to bypass them.
enum PermissionService {
    /// Full Disk Access can't be queried directly; probing a TCC-protected location is the supported pattern.
    static func hasFullDiskAccess(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Bool {
        let safari = home.appendingPathComponent("Library/Safari").path
        if (try? FileManager.default.contentsOfDirectory(atPath: safari)) != nil { return true }
        if let handle = FileHandle(forReadingAtPath: "/Library/Application Support/com.apple.TCC/TCC.db") {
            try? handle.close()
            return true
        }
        return false
    }

    static func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }
}

enum NotificationService {
    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Posts a notification only when enabled and the app is in the background.
    @MainActor
    static func notify(title: String, body: String, settings: AppSettings) {
        guard settings.notificationsEnabled, !NSApplication.shared.isActive else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}

enum FinderActions {
    static func reveal(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    static func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    static func openTrash() {
        NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash"))
    }

    @MainActor
    static func chooseFolders(message: String, multiple: Bool = true, startingAt: URL? = nil) -> [URL] {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = multiple
        panel.canCreateDirectories = false
        panel.message = message
        panel.prompt = "Choose"
        panel.directoryURL = startingAt ?? FileManager.default.homeDirectoryForCurrentUser
        return panel.runModal() == .OK ? panel.urls : []
    }
}

@MainActor
final class IconProvider {
    static let shared = IconProvider()
    private let cache = NSCache<NSString, NSImage>()

    func icon(for url: URL) -> NSImage {
        let key = url.path as NSString
        if let cached = cache.object(forKey: key) { return cached }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        cache.setObject(image, forKey: key)
        return image
    }
}

/// Transient in-app notifications.
@MainActor
@Observable
final class ToastCenter {
    enum Style {
        case success, info, warning, error
    }

    struct Toast: Identifiable, Equatable {
        let id = UUID()
        let style: Style
        let message: String
    }

    private(set) var current: Toast?
    @ObservationIgnored private var dismissTask: Task<Void, Never>?

    func show(_ message: String, style: Style = .success) {
        current = Toast(style: style, message: message)
        dismissTask?.cancel()
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self?.current = nil
        }
    }

    func dismiss() { current = nil }
}
