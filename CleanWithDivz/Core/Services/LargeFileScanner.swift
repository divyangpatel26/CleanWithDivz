import Foundation

/// Finds files at or above a size threshold inside user-chosen folders.
///
/// Application bundles and other code bundles are never descended into or listed. Document
/// packages (e.g. a Photos library or Final Cut library) are listed as a single item.
struct LargeFileScanner: Sendable {
    var roots: [URL]
    var excluded: [URL]
    var minimumSize: Int64
    var includeHidden = false

    static let codeBundleExtensions: Set<String> = [
        "app", "framework", "bundle", "plugin", "kext", "appex", "xpc", "prefpane", "qlgenerator",
        "mdimporter", "saver", "systemextension", "driver", "component", "vst", "vst3", "dext",
    ]

    /// Removes roots nested inside other roots so nothing is scanned twice.
    static func normalizedRoots(_ roots: [URL]) -> [URL] {
        let unique = Array(Set(roots.map { $0.standardizedFileURL })).sorted { $0.path.count < $1.path.count }
        var result: [URL] = []
        for root in unique where !result.contains(where: { root == $0 || root.isDescendant(of: $0) }) {
            result.append(root)
        }
        return result
    }

    func scan(counter: ScanCounter? = nil) async throws -> [LargeFile] {
        var found: [URL: LargeFile] = [:]
        let roots = Self.normalizedRoots(roots)
        let options = WalkOptions(
            skipHidden: !includeHidden,
            skipPackageDescendants: true,
            excludedPaths: excluded.map(\.path) + SafetyGuard.systemPrefixes + ["/System/Volumes"]
        )
        var kindCache: [String: FileKind] = [:]

        for (index, root) in roots.enumerated() {
            try Task.checkCancellation()
            counter?.setFraction(Double(index) / Double(max(roots.count, 1)))
            try FileSystemScanner.walk(root, options: options, counter: counter) { entry in
                if entry.isSymlink { return .proceed }
                let ext = entry.url.pathExtension.lowercased()
                if entry.isDirectory {
                    guard entry.isPackage else { return .proceed }
                    if Self.codeBundleExtensions.contains(ext) { return .skipDescendants }
                    let summary = try FileSystemScanner.summarize(entry.url, counter: counter)
                    if summary.size >= minimumSize {
                        found[entry.url] = LargeFile(
                            url: entry.url, name: entry.url.lastPathComponent,
                            kind: FileKind.classify(extension: ext, cache: &kindCache),
                            size: summary.size, modified: summary.latestModification, isPackage: true)
                    }
                    return .skipDescendants
                }
                if entry.size >= minimumSize {
                    found[entry.url] = LargeFile(
                        url: entry.url, name: entry.url.lastPathComponent,
                        kind: FileKind.classify(extension: ext, cache: &kindCache),
                        size: entry.size, modified: entry.modified, isPackage: false)
                }
                return .proceed
            }
        }
        counter?.setFraction(1)
        return found.values.sorted { $0.size > $1.size }
    }
}
