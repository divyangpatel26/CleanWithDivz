import Foundation

/// Analyses one folder level for Space Lens: every direct child with its recursive size.
struct FolderAnalyzer: Sendable {
    var includeHidden = true

    func analyze(_ url: URL, counter: ScanCounter? = nil) async throws -> FolderLevel {
        let rootEntry = FileSystemScanner.entry(for: url)
        let children: [URL]
        do {
            children = try FileManager.default.contentsOfDirectory(
                at: url, includingPropertiesForKeys: FileSystemScanner.keys,
                options: includeHidden ? [] : [.skipsHiddenFiles])
        } catch {
            throw ScanError.unreadable(url.path)
        }

        let results = try await children.concurrentMap(maxConcurrency: 8) { child in
            try Self.analyzeChild(child, counter: counter)
        }

        var kinds: [FileKind: Int64] = [:]
        var nodes: [FolderNode] = []
        var total: Int64 = 0, files = 0, folders = 0, unreadable = 0
        for result in results {
            guard let result else { unreadable += 1; continue }
            let (node, childKinds) = result
            nodes.append(node)
            total += node.size
            files += node.isDirectory ? node.fileCount : 1
            folders += node.isDirectory ? node.folderCount + 1 : 0
            unreadable += node.unreadable
            for (kind, size) in childKinds { kinds[kind, default: 0] += size }
        }
        return FolderLevel(
            url: url, children: nodes.sorted { $0.size > $1.size }, totalSize: total,
            fileCount: files, folderCount: folders, modified: rootEntry?.modified,
            kindBreakdown: kinds, unreadable: unreadable)
    }

    static func analyzeChild(_ url: URL, counter: ScanCounter?) throws -> (FolderNode, [FileKind: Int64])? {
        guard let entry = FileSystemScanner.entry(for: url) else { return nil }
        let name = FileManager.default.displayName(atPath: url.path)

        if entry.isSymlink {
            let node = FolderNode(url: url, name: name, isDirectory: false, isPackage: false, isSymlink: true,
                                  size: 0, fileCount: 0, folderCount: 0, modified: entry.modified,
                                  dominantKind: .other, unreadable: 0)
            return (node, [:])
        }
        if !entry.isDirectory {
            counter?.recordFile(bytes: entry.size)
            let kind = FileKind.classify(url)
            let node = FolderNode(url: url, name: name, isDirectory: false, isPackage: false, isSymlink: false,
                                  size: entry.size, fileCount: 1, folderCount: 0, modified: entry.modified,
                                  dominantKind: kind, unreadable: 0)
            return (node, [kind: entry.size])
        }

        var kinds: [FileKind: Int64] = [:]
        var cache: [String: FileKind] = [:]
        var size: Int64 = 0, files = 0, folders = 0
        var latest = entry.modified
        let unreadable = try FileSystemScanner.walk(url, counter: counter) { child in
            if child.isDirectory {
                folders += 1
            } else if !child.isSymlink {
                files += 1
                size += child.size
                kinds[FileKind.classify(extension: child.url.pathExtension, cache: &cache), default: 0] += child.size
            }
            if let modified = child.modified, modified > (latest ?? .distantPast) { latest = modified }
            return .proceed
        }
        let packageKind = entry.isPackage ? FileKind.classify(url) : nil
        let dominant = packageKind.flatMap { $0 == .other ? nil : $0 }
            ?? kinds.max { $0.value < $1.value }?.key ?? .other
        let node = FolderNode(url: url, name: name, isDirectory: true, isPackage: entry.isPackage, isSymlink: false,
                              size: size, fileCount: files, folderCount: folders, modified: latest,
                              dominantKind: dominant, unreadable: unreadable)
        return (node, kinds)
    }
}
