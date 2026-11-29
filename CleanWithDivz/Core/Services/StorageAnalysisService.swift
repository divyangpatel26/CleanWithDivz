import Foundation

struct StorageAnalysisResult: Sendable {
    let breakdown: StorageBreakdown
    /// Large files found during the same walk (outside excluded folders, packages and hidden paths).
    let largeFiles: [LargeFile]
}

/// Measures how the startup disk is used by walking /Applications and the user's home folder once.
///
/// Every number comes from the filesystem. "System Data" is the remainder between the volume's used
/// space and what was measured, and is labelled as such in the UI.
struct StorageAnalysisService: Sendable {
    var home: URL
    var applicationRoots: [URL]
    var largeFileThreshold: Int64?
    var largeFileExclusions: [URL] = []

    func analyze(disk: DiskInfo, counter: ScanCounter? = nil) async throws -> StorageAnalysisResult {
        var bytes: [StorageCategory: Int64] = [:]
        var folders: [String: Int64] = [:]
        var large: [LargeFile] = []
        var unreadable = 0
        var kindCache: [String: FileKind] = [:]
        // Use the canonical spelling: the enumerator reports children through resolved symlinks.
        let homePath = home.canonicalPath
        let homeVariants = home.pathVariants

        // 1. Applications outside the home folder.
        for root in applicationRoots {
            let insideHome = root.pathVariants.contains { path in homeVariants.contains { path.hasPrefix($0 + "/") } }
            guard !insideHome, root.existsWithoutFollowingLinks else { continue }
            unreadable += try FileSystemScanner.walk(
                root, options: WalkOptions(skipPackageDescendants: true, maxDepth: 3), counter: counter
            ) { entry in
                guard entry.isDirectory, entry.url.pathExtension.lowercased() == "app" else { return .proceed }
                let summary = try FileSystemScanner.summarize(entry.url, counter: counter)
                bytes[.applications, default: 0] += summary.size
                unreadable += summary.unreadable
                return .skipDescendants
            }
        }

        // 2. Everything in the home folder, classified by type.
        let exclusions = largeFileExclusions.flatMap(\.pathVariants)
        var packageStack: [String] = []
        unreadable += try FileSystemScanner.walk(URL(fileURLWithPath: homePath, isDirectory: true), counter: counter) { entry in
            let path = entry.url.path
            while let last = packageStack.last, !path.hasPrefix(last + "/") { packageStack.removeLast() }
            if entry.isSymlink { return .proceed }
            let top = Self.topLevelName(of: path, home: homePath)

            if entry.isDirectory {
                guard entry.isPackage else { return .proceed }
                if entry.url.pathExtension.lowercased() == "app" {
                    let summary = try FileSystemScanner.summarize(entry.url, counter: counter)
                    bytes[.applications, default: 0] += summary.size
                    folders[top, default: 0] += summary.size
                    return .skipDescendants
                }
                packageStack.append(path)
                return .proceed
            }

            let kind = FileKind.classify(extension: entry.url.pathExtension, cache: &kindCache)
            bytes[kind.storageCategory, default: 0] += entry.size
            folders[top, default: 0] += entry.size

            if let threshold = largeFileThreshold, entry.size >= threshold, packageStack.isEmpty,
               !Self.isHidden(path, home: homePath),
               !exclusions.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) {
                large.append(LargeFile(
                    url: entry.url, name: entry.url.lastPathComponent, kind: kind,
                    size: entry.size, modified: entry.modified, isPackage: false))
            }
            return .proceed
        }

        let topFolders = folders
            .map { FolderUsage(url: home.appendingPathComponent($0.key), name: $0.key, size: $0.value) }
            .sorted { $0.size > $1.size }

        let breakdown = StorageBreakdown(
            measured: bytes, disk: disk, filesScanned: counter?.snapshot.files ?? 0,
            unreadableItems: unreadable, topFolders: Array(topFolders.prefix(12)), date: Date())
        return StorageAnalysisResult(breakdown: breakdown, largeFiles: large.sorted { $0.size > $1.size })
    }

    static func topLevelName(of path: String, home: String) -> String {
        guard path.count > home.count + 1 else { return "Home" }
        let relative = path.dropFirst(home.count + 1)
        return relative.split(separator: "/", maxSplits: 1).first.map(String.init) ?? "Home"
    }

    static func isHidden(_ path: String, home: String) -> Bool {
        let relative = path.hasPrefix(home + "/") ? String(path.dropFirst(home.count + 1)) : path
        return relative.split(separator: "/").contains { $0.hasPrefix(".") }
    }
}
