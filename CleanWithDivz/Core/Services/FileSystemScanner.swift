import Foundation

/// A single filesystem item read with `lstat` semantics (symbolic links are never followed).
struct FileEntry: Sendable {
    let url: URL
    let isDirectory: Bool
    let isRegularFile: Bool
    let isSymlink: Bool
    let isPackage: Bool
    /// Allocated (on-disk) size. Zero for directories and symbolic links.
    let size: Int64
    let modified: Date?
}

struct DirectorySummary: Sendable, Equatable {
    var size: Int64 = 0
    var fileCount = 0
    var folderCount = 0
    var latestModification: Date?
    var unreadable = 0
}

struct WalkOptions: Sendable {
    var skipHidden = false
    var skipPackageDescendants = false
    /// Absolute paths whose subtrees are never visited.
    var excludedPaths: [String] = []
    /// Maximum enumerator depth (1 = direct children only).
    var maxDepth: Int?
}

enum WalkDecision {
    case proceed
    case skipDescendants
}

enum ScanError: LocalizedError, Equatable {
    case unreadable(String)

    var errorDescription: String? {
        switch self {
        case .unreadable(let path): "“\((path as NSString).abbreviatingWithTildeInPath)” couldn't be read. Check permissions or grant Full Disk Access."
        }
    }
}

/// Low-level, allocation-light directory traversal shared by every scanner.
///
/// Safety properties:
/// * symbolic links are reported but never traversed (including a symlinked root),
/// * permission-denied items are counted and skipped rather than aborting the scan,
/// * cancellation of the surrounding `Task` is honoured.
enum FileSystemScanner {
    static let keys: [URLResourceKey] = [
        .isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .isPackageKey,
        .fileSizeKey, .fileAllocatedSizeKey, .totalFileAllocatedSizeKey, .contentModificationDateKey,
    ]
    static let keySet = Set(keys)

    static func entry(for url: URL) -> FileEntry? {
        guard let values = try? url.resourceValues(forKeys: keySet) else { return nil }
        let isLink = values.isSymbolicLink ?? false
        let isDir = (values.isDirectory ?? false) && !isLink
        let allocated = Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? values.fileSize ?? 0)
        return FileEntry(
            url: url,
            isDirectory: isDir,
            isRegularFile: values.isRegularFile ?? false,
            isSymlink: isLink,
            isPackage: isDir && (values.isPackage ?? false),
            size: (isDir || isLink) ? 0 : allocated,
            modified: values.contentModificationDate
        )
    }

    /// Visits every descendant of `root` (not `root` itself). Returns the number of unreadable items.
    @discardableResult
    static func walk(
        _ root: URL,
        options: WalkOptions = WalkOptions(),
        counter: ScanCounter? = nil,
        visit: (FileEntry) throws -> WalkDecision
    ) throws -> Int {
        if let values = try? root.resourceValues(forKeys: [.isSymbolicLinkKey]), values.isSymbolicLink == true {
            return 0
        }
        var enumOptions: FileManager.DirectoryEnumerationOptions = []
        if options.skipHidden { enumOptions.insert(.skipsHiddenFiles) }
        if options.skipPackageDescendants { enumOptions.insert(.skipsPackageDescendants) }

        let errors = AtomicCount()
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: keys,
            options: enumOptions,
            errorHandler: { _, _ in
                errors.increment()
                counter?.recordError()
                return true
            }
        ) else {
            throw ScanError.unreadable(root.path)
        }

        // The enumerator may report children through resolved symlinks (e.g. /private/var), so match both spellings.
        let excluded = options.excludedPaths
            .filter { !$0.isEmpty }
            .flatMap { URL(fileURLWithPath: $0).pathVariants }
        var tick = 0
        while let next = enumerator.nextObject() {
            guard let url = next as? URL else { continue }
            tick &+= 1
            if tick % 512 == 0, Task.isCancelled { throw CancellationError() }

            if let maxDepth = options.maxDepth, enumerator.level > maxDepth {
                enumerator.skipDescendants()
                continue
            }
            if !excluded.isEmpty {
                let path = url.path
                if excluded.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) {
                    enumerator.skipDescendants()
                    continue
                }
            }
            guard let entry = entry(for: url) else {
                errors.increment()
                counter?.recordError()
                continue
            }
            if entry.isDirectory {
                counter?.recordFolder(url.path)
            } else {
                counter?.recordFile(bytes: entry.size)
            }
            if try visit(entry) == .skipDescendants {
                enumerator.skipDescendants()
            }
        }
        if Task.isCancelled { throw CancellationError() }
        return errors.value
    }

    /// Recursive size and item counts of a file or folder.
    static func summarize(_ url: URL, options: WalkOptions = WalkOptions(), counter: ScanCounter? = nil) throws -> DirectorySummary {
        guard let root = entry(for: url) else { return DirectorySummary(unreadable: 1) }
        if root.isSymlink { return DirectorySummary(fileCount: 1, latestModification: root.modified) }
        if !root.isDirectory {
            counter?.recordFile(bytes: root.size)
            return DirectorySummary(size: root.size, fileCount: 1, latestModification: root.modified)
        }
        var summary = DirectorySummary(latestModification: root.modified)
        summary.unreadable = try walk(url, options: options, counter: counter) { entry in
            if entry.isDirectory {
                summary.folderCount += 1
            } else {
                summary.fileCount += 1
                summary.size += entry.size
            }
            if let modified = entry.modified, modified > (summary.latestModification ?? .distantPast) {
                summary.latestModification = modified
            }
            return .proceed
        }
        return summary
    }
}
