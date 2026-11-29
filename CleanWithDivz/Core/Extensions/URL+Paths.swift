import Foundation

extension URL {
    /// Path with the home directory replaced by `~`.
    var abbreviatedPath: String { (path as NSString).abbreviatingWithTildeInPath }

    /// Abbreviated path of the containing folder.
    var parentDisplayPath: String { deletingLastPathComponent().abbreviatedPath }

    /// `true` when `self` is strictly inside `ancestor` (string-based, no symlink resolution).
    func isDescendant(of ancestor: URL) -> Bool {
        let base = ancestor.standardizedFileURL.path
        let mine = standardizedFileURL.path
        return mine.hasPrefix(base.hasSuffix("/") ? base : base + "/")
    }

    /// Fully resolved absolute path (symlinks such as /var → /private/var resolved). Falls back to the
    /// standardized path when the item doesn't exist.
    var canonicalPath: String {
        guard let resolved = realpath(standardizedFileURL.path, nil) else { return standardizedFileURL.path }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// The standardized and canonical spellings of this path, for prefix comparisons.
    var pathVariants: [String] {
        let standard = standardizedFileURL.path
        let canonical = canonicalPath
        return standard == canonical ? [standard] : [standard, canonical]
    }

    /// `lstat`-style existence check that also reports broken symbolic links.
    var existsWithoutFollowingLinks: Bool {
        (try? FileManager.default.attributesOfItem(atPath: path)) != nil
    }
}

extension Int64 {
    /// Human readable size using Finder's decimal convention.
    var formattedBytes: String { ByteCountFormatter.string(fromByteCount: self, countStyle: .file) }
}

extension Int {
    var formattedCount: String { formatted(.number) }
}

extension Date {
    var shortDisplay: String { formatted(date: .abbreviated, time: .shortened) }
    var relativeDisplay: String { formatted(.relative(presentation: .named)) }
}
