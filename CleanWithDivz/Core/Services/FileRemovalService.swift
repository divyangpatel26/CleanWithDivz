import Foundation

/// Abstracts the actual filesystem mutation so tests can run without touching the user's Trash.
protocol TrashBackend: Sendable {
    func moveToTrash(_ url: URL) throws -> URL?
    func deletePermanently(_ url: URL) throws
}

struct SystemTrashBackend: TrashBackend {
    func moveToTrash(_ url: URL) throws -> URL? {
        var resulting: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &resulting)
        return resulting as URL?
    }

    func deletePermanently(_ url: URL) throws {
        try FileManager.default.removeItem(at: url)
    }
}

/// The single code path through which every feature removes files.
struct FileRemovalService: Sendable {
    let backend: any TrashBackend
    let safety: SafetyGuard

    /// Removes `targets` one by one. Items nested inside another target are skipped (they go with
    /// their parent). Every item is validated by `SafetyGuard` first. Never throws: failures are
    /// reported per item in the outcome.
    func remove(
        _ targets: [RemovalTarget],
        mode: RemovalMode,
        progress: (@Sendable (Int) -> Void)? = nil
    ) -> RemovalOutcome {
        var outcome = RemovalOutcome(mode: mode)
        var handled: [String] = []
        let ordered = targets.sorted { $0.url.standardizedFileURL.path.count < $1.url.standardizedFileURL.path.count }

        for (index, target) in ordered.enumerated() {
            defer { progress?(index + 1) }
            let path = target.url.standardizedFileURL.path
            if handled.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) { continue }
            do {
                try safety.validate(target.url)
                switch mode {
                case .trash:
                    let trashURL = try backend.moveToTrash(target.url)
                    outcome.removed.append(RemovedItem(url: target.url, trashURL: trashURL, size: target.size))
                case .permanent:
                    try backend.deletePermanently(target.url)
                    outcome.removed.append(RemovedItem(url: target.url, trashURL: nil, size: target.size))
                }
                handled.append(path)
            } catch {
                outcome.failed.append(FailedRemoval(
                    url: target.url,
                    reason: Self.describe(error),
                    isPermissionError: Self.isPermissionError(error)
                ))
            }
        }
        return outcome
    }

    static func isPermissionError(_ error: Error) -> Bool {
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain,
           [NSFileWriteNoPermissionError, NSFileReadNoPermissionError].contains(ns.code) {
            return true
        }
        if ns.domain == NSPOSIXErrorDomain, [EACCES, EPERM].contains(Int32(ns.code)) { return true }
        if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? Error { return isPermissionError(underlying) }
        return false
    }

    static func describe(_ error: Error) -> String {
        if let violation = error as? SafetyViolation { return violation.localizedDescription }
        if isPermissionError(error) {
            return "Permission denied. The item may be protected by macOS or require administrator rights."
        }
        return (error as NSError).localizedDescription
    }
}
