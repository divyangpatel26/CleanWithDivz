import Foundation

/// Finds files in ~/Library that can be reliably attributed to one application.
///
/// Attribution rules, from most to least reliable:
/// 1. Exact bundle-identifier names (`Caches/com.vendor.app`, `Preferences/com.vendor.app.plist`).
/// 2. Reverse-DNS prefix (`com.vendor.app.helper`) unless a *more specific* installed app owns it.
/// 3. App group containers declared in the app's code signature, or named after the bundle ID.
/// 4. Folders named exactly like the app in Application Support / Caches / Logs.
///
/// Items another installed app also claims are flagged `isShared` and never pre-selected.
struct AssociatedFilesFinder: Sendable {
    let library: URL
    let installedApps: [InstalledApp]

    static let genericNames: Set<String> = [
        "apple", "google", "microsoft", "adobe", "mozilla", "jetbrains", "default", "data", "cache", "caches",
        "logs", "helper", "update", "updater", "support", "common", "shared", "app", "application",
    ]

    func find(for app: InstalledApp) -> [AssociatedFile] {
        var candidates: [(url: URL, kind: AssociatedFileKind, reason: String, shared: Bool)] = []
        func add(_ url: URL, _ kind: AssociatedFileKind, _ reason: String, shared: Bool = false) {
            guard url.existsWithoutFollowingLinks else { return }
            candidates.append((url, kind, reason, shared))
        }
        let lib = library
        let others = installedApps.filter { $0.id != app.id }

        if let id = app.bundleID, Self.isReliableIdentifier(id) {
            let exact = "Named after the bundle identifier"
            add(lib.appendingPathComponent("Application Support/\(id)"), .applicationSupport, exact)
            add(lib.appendingPathComponent("Caches/\(id)"), .caches, exact)
            add(lib.appendingPathComponent("Preferences/\(id).plist"), .preferences, exact)
            add(lib.appendingPathComponent("Containers/\(id)"), .containers, exact)
            add(lib.appendingPathComponent("Application Scripts/\(id)"), .scripts, exact)
            add(lib.appendingPathComponent("Logs/\(id)"), .logs, exact)
            add(lib.appendingPathComponent("Saved Application State/\(id).savedState"), .savedState, exact)
            add(lib.appendingPathComponent("HTTPStorages/\(id)"), .webData, exact)
            add(lib.appendingPathComponent("HTTPStorages/\(id).binarycookies"), .webData, exact)
            add(lib.appendingPathComponent("WebKit/\(id)"), .webData, exact)
            add(lib.appendingPathComponent("Cookies/\(id).binarycookies"), .webData, exact)

            let prefixFolders: [(String, AssociatedFileKind)] = [
                ("Preferences", .preferences), ("Preferences/ByHost", .preferences), ("Caches", .caches),
                ("Application Support", .applicationSupport), ("LaunchAgents", .launchAgents),
                ("Containers", .containers), ("Logs", .logs), ("HTTPStorages", .webData),
            ]
            for (folder, kind) in prefixFolders {
                for child in children(of: lib.appendingPathComponent(folder)) {
                    let name = child.lastPathComponent
                    guard name.hasPrefix(id + "."), !ownedByMoreSpecificApp(name, than: id, others: others) else { continue }
                    add(child, kind, "Starts with the bundle identifier")
                }
            }

            for child in children(of: lib.appendingPathComponent("Group Containers")) {
                let name = child.lastPathComponent
                let declared = app.appGroups.contains(name)
                guard declared || name == "group.\(id)" || name.hasSuffix(".\(id)") else { continue }
                let shared = others.contains { $0.appGroups.contains(name) }
                add(child, .groupContainers,
                    declared ? "App group declared in the app's signature" : "Named after the bundle identifier",
                    shared: shared)
            }
        }

        let name = app.name
        if name.count >= 4, !Self.genericNames.contains(name.lowercased()) {
            let shared = others.contains { $0.name.caseInsensitiveCompare(name) == .orderedSame }
            for (folder, kind) in [("Application Support", AssociatedFileKind.applicationSupport),
                                   ("Caches", .caches), ("Logs", .logs)] {
                add(lib.appendingPathComponent("\(folder)/\(name)"), kind, "Folder name matches the app name", shared: shared)
            }
        }

        var seen = Set<String>()
        let unique = candidates.filter { seen.insert($0.url.standardizedFileURL.path).inserted }
        // Drop items nested inside another candidate (their size is already included).
        let paths = unique.map { $0.url.standardizedFileURL.path }
        let topLevel = unique.filter { candidate in
            let path = candidate.url.standardizedFileURL.path
            return !paths.contains { path != $0 && path.hasPrefix($0 + "/") }
        }
        return topLevel.map { candidate in
            let size = (try? FileSystemScanner.summarize(candidate.url).size) ?? 0
            return AssociatedFile(url: candidate.url, kind: candidate.kind, size: size,
                                  reason: candidate.reason, isShared: candidate.shared)
        }
        .sorted { $0.size > $1.size }
    }

    /// Total size of non-shared associated files per app id (used by Smart Scan).
    static func totalSizes(for apps: [InstalledApp], library: URL, counter: ScanCounter? = nil) async throws -> [String: Int64] {
        let finder = AssociatedFilesFinder(library: library, installedApps: apps)
        let step = 1.0 / Double(max(apps.count, 1))
        let sizes = try await apps.concurrentMap(maxConcurrency: 6) { app -> (String, Int64) in
            try Task.checkCancellation()
            defer { counter?.advanceFraction(by: step) }
            let total = finder.find(for: app).filter { !$0.isShared }.reduce(Int64(0)) { $0 + $1.size }
            return (app.id, total)
        }
        return Dictionary(sizes, uniquingKeysWith: { first, _ in first })
    }

    static func isReliableIdentifier(_ id: String) -> Bool {
        id.count >= 5 && id.split(separator: ".").count >= 2 && !id.contains("/")
    }

    private func ownedByMoreSpecificApp(_ name: String, than id: String, others: [InstalledApp]) -> Bool {
        others.contains { other in
            guard let otherID = other.bundleID, otherID.count > id.count, otherID.hasPrefix(id + ".") else { return false }
            return name == otherID || name.hasPrefix(otherID + ".")
        }
    }

    private func children(of folder: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [])) ?? []
    }
}
