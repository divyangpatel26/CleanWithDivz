import AppKit
import Foundation

/// Where to look for junk and how to turn what's there into reviewable items.
struct JunkLocation: Sendable, Hashable {
    enum Mode: Sendable, Hashable {
        /// Every direct child of the folder becomes one item (e.g. each app's cache folder).
        case eachChild
        /// The folder itself is one item.
        case wholeItem
        /// Every file below the folder becomes one item (e.g. diagnostic reports).
        case eachFile
    }

    let url: URL
    let category: JunkCategory
    let mode: Mode
    var minimumAge: TimeInterval = 0
    var excludedNames: Set<String> = []
}

struct BrowserCache: Sendable {
    let folder: String
    let name: String
    let bundleID: String
}

/// Finds safely removable files in user-accessible locations only. Never looks at system folders.
struct JunkScanner: Sendable {
    var locations: [JunkLocation]
    var protectedNames: Set<String> = JunkScanner.defaultProtectedNames
    var runningBundleIDs: Set<String> = []
    var now = Date()

    static let browsers: [BrowserCache] = [
        BrowserCache(folder: "com.apple.Safari", name: "Safari", bundleID: "com.apple.Safari"),
        BrowserCache(folder: "Google", name: "Google Chrome", bundleID: "com.google.Chrome"),
        BrowserCache(folder: "com.google.Chrome", name: "Google Chrome", bundleID: "com.google.Chrome"),
        BrowserCache(folder: "Firefox", name: "Firefox", bundleID: "org.mozilla.firefox"),
        BrowserCache(folder: "Mozilla", name: "Firefox", bundleID: "org.mozilla.firefox"),
        BrowserCache(folder: "org.mozilla.firefox", name: "Firefox", bundleID: "org.mozilla.firefox"),
        BrowserCache(folder: "BraveSoftware", name: "Brave", bundleID: "com.brave.Browser"),
        BrowserCache(folder: "com.brave.Browser", name: "Brave", bundleID: "com.brave.Browser"),
        BrowserCache(folder: "Microsoft Edge", name: "Microsoft Edge", bundleID: "com.microsoft.edgemac"),
        BrowserCache(folder: "com.microsoft.edgemac", name: "Microsoft Edge", bundleID: "com.microsoft.edgemac"),
        BrowserCache(folder: "company.thebrowser.Browser", name: "Arc", bundleID: "company.thebrowser.Browser"),
        BrowserCache(folder: "com.operasoftware.Opera", name: "Opera", bundleID: "com.operasoftware.Opera"),
        BrowserCache(folder: "com.vivaldi.Vivaldi", name: "Vivaldi", bundleID: "com.vivaldi.Vivaldi"),
    ]

    /// Cache folders that hold live system state rather than disposable data.
    static let defaultProtectedNames: Set<String> = [
        "com.apple.HomeKit", "CloudKit", "com.apple.bird", "com.apple.akd", "com.apple.containermanagerd",
        "com.apple.ap.adprivacyd", "com.apple.nsurlsessiond", "FamilyCircle", "com.apple.iCloudHelper",
        "com.apple.Safari.SafeBrowsing", "com.apple.amsengagementd", "com.apple.ScreenTimeAgent",
        "com.apple.findmy.fmipcore", "com.apple.passd", "PassKit", "com.apple.TCC", "com.apple.AppleMediaServices",
        "com.apple.appstoreagent", "com.apple.commerce", "com.apple.icloud.fmfd", ".DS_Store",
    ]

    static func defaultLocations(
        home: URL,
        temporaryDirectory: URL,
        diagnosticAgeDays: Int,
        tempAgeDays: Int
    ) -> [JunkLocation] {
        let library = home.appendingPathComponent("Library", isDirectory: true)
        let caches = library.appendingPathComponent("Caches", isDirectory: true)
        let logs = library.appendingPathComponent("Logs", isDirectory: true)
        let developer = library.appendingPathComponent("Developer", isDirectory: true)
        let day: TimeInterval = 86_400

        var list = [
            JunkLocation(url: caches, category: .appCaches, mode: .eachChild,
                         excludedNames: Set(browsers.map(\.folder))),
        ]
        list += browsers.map {
            JunkLocation(url: caches.appendingPathComponent($0.folder), category: .browserCaches, mode: .wholeItem)
        }
        list += [
            JunkLocation(url: temporaryDirectory, category: .tempFiles, mode: .eachChild,
                         minimumAge: TimeInterval(max(tempAgeDays, 1)) * day),
            JunkLocation(url: logs, category: .userLogs, mode: .eachChild, excludedNames: ["DiagnosticReports"]),
            JunkLocation(url: logs.appendingPathComponent("DiagnosticReports"), category: .diagnosticReports,
                         mode: .eachFile, minimumAge: TimeInterval(max(diagnosticAgeDays, 0)) * day),
            JunkLocation(url: developer.appendingPathComponent("Xcode/DerivedData"), category: .developerJunk, mode: .eachChild),
            JunkLocation(url: developer.appendingPathComponent("CoreSimulator/Caches"), category: .developerJunk, mode: .wholeItem),
        ]
        return list
    }

    func scan(counter: ScanCounter? = nil) async throws -> [JunkItem] {
        var results: [JunkItem] = []
        for (index, location) in locations.enumerated() {
            try Task.checkCancellation()
            counter?.setFraction(Double(index) / Double(max(locations.count, 1)))
            counter?.setCurrentPath(location.url.path)
            results += try await scan(location, counter: counter)
        }
        counter?.setFraction(1)
        var seen = Set<URL>()
        return results
            .filter { seen.insert($0.url.standardizedFileURL).inserted }
            .sorted { $0.size > $1.size }
    }

    private func scan(_ location: JunkLocation, counter: ScanCounter?) async throws -> [JunkItem] {
        guard location.url.existsWithoutFollowingLinks,
              FileSystemScanner.entry(for: location.url)?.isSymlink == false else { return [] }

        switch location.mode {
        case .wholeItem:
            return try makeItem(location.url, location: location, counter: counter).map { [$0] } ?? []

        case .eachChild:
            let children: [URL]
            do {
                children = try FileManager.default.contentsOfDirectory(
                    at: location.url, includingPropertiesForKeys: FileSystemScanner.keys, options: [])
            } catch {
                counter?.recordError()
                return []
            }
            let eligible = children.filter { isEligible($0, in: location) }
            let scanner = self
            let items = try await eligible.concurrentMap(maxConcurrency: 6) { url in
                try scanner.makeItem(url, location: location, counter: counter)
            }
            return items.compactMap { $0 }

        case .eachFile:
            var items: [JunkItem] = []
            try FileSystemScanner.walk(location.url, counter: counter) { entry in
                guard !entry.isDirectory, !entry.isSymlink, entry.size > 0,
                      isOldEnough(entry.modified, minimumAge: location.minimumAge) else { return .proceed }
                items.append(JunkItem(
                    url: entry.url, name: entry.url.lastPathComponent, category: location.category,
                    size: entry.size, fileCount: 1, modified: entry.modified, isInUse: false))
                return .proceed
            }
            return items
        }
    }

    func isEligible(_ url: URL, in location: JunkLocation) -> Bool {
        let name = url.lastPathComponent
        if name.hasPrefix(".") || location.excludedNames.contains(name) || protectedNames.contains(name) { return false }
        guard let entry = FileSystemScanner.entry(for: url), !entry.isSymlink else { return false }
        return entry.isDirectory || entry.isRegularFile
    }

    func makeItem(_ url: URL, location: JunkLocation, counter: ScanCounter?) throws -> JunkItem? {
        let summary = try FileSystemScanner.summarize(url, counter: counter)
        guard summary.size > 0, isOldEnough(summary.latestModification, minimumAge: location.minimumAge) else { return nil }
        let folder = url.lastPathComponent
        let browser = location.category == .browserCaches ? Self.browsers.first { $0.folder == folder } : nil
        let owner = browser?.bundleID ?? (folder.contains(".") ? folder : nil)
        let inUse = owner.map { runningBundleIDs.contains($0) } ?? false
        let name = browser.map { "\($0.name) Cache" } ?? Self.displayName(for: folder, category: location.category)
        return JunkItem(
            url: url, name: name, category: location.category, size: summary.size,
            fileCount: summary.fileCount, modified: summary.latestModification, isInUse: inUse)
    }

    func isOldEnough(_ date: Date?, minimumAge: TimeInterval) -> Bool {
        guard minimumAge > 0, let date else { return true }
        return now.timeIntervalSince(date) >= minimumAge
    }

    static func displayName(for folder: String, category: JunkCategory) -> String {
        switch category {
        case .appCaches, .userLogs:
            if folder.contains("."), let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: folder) {
                return appURL.deletingPathExtension().lastPathComponent
            }
            return folder
        case .developerJunk:
            // DerivedData folders look like "MyProject-abcdefghijk".
            let parts = folder.split(separator: "-")
            if parts.count > 1, let hash = parts.last, hash.count >= 20 {
                return parts.dropLast().joined(separator: "-") + " (DerivedData)"
            }
            return folder
        default:
            return folder
        }
    }
}
