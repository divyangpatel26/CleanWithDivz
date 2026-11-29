import Foundation
import XCTest
@testable import CleanWithDivz

/// Temporary directory tree that removes itself; every test works only inside it.
final class TempTree {
    let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanWithDivzTests-\(UUID().uuidString)", isDirectory: true)
            .standardizedFileURL
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit {
        // Restore permissions so cleanup can't be blocked by chmod tests.
        if let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) {
            for case let url as URL in enumerator {
                try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
            }
        }
        try? FileManager.default.removeItem(at: root)
    }

    @discardableResult
    func file(_ relative: String, bytes: Int = 1, modified: Date? = nil) throws -> URL {
        let url = root.appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x41, count: bytes).write(to: url)
        if let modified {
            try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path)
        }
        return url
    }

    @discardableResult
    func folder(_ relative: String) throws -> URL {
        let url = root.appendingPathComponent(relative, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func symlink(_ relative: String, to destination: String) throws -> URL {
        let url = root.appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: url.path, withDestinationPath: destination)
        return url
    }

    /// Creates a minimal `.app` bundle with an Info.plist.
    @discardableResult
    func app(_ relative: String, bundleID: String, version: String = "1.0", payload: Int = 4096) throws -> URL {
        let url = root.appendingPathComponent(relative, isDirectory: true)
        let contents = url.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contents.appendingPathComponent("MacOS"), withIntermediateDirectories: true)
        let info: [String: Any] = [
            "CFBundleIdentifier": bundleID,
            "CFBundleShortVersionString": version,
            "CFBundleName": url.deletingPathExtension().lastPathComponent,
            "NSHumanReadableCopyright": "© 2024 Example Corp. All rights reserved.",
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try data.write(to: contents.appendingPathComponent("Info.plist"))
        try Data(repeating: 0, count: payload).write(to: contents.appendingPathComponent("MacOS/binary"))
        return url
    }
}

/// Moves "trashed" items into a folder inside the test tree instead of the user's real Trash.
final class FakeTrashBackend: TrashBackend, @unchecked Sendable {
    let trash: URL
    private(set) var trashed: [URL] = []
    private let lock = NSLock()

    init(trash: URL) { self.trash = trash }

    func moveToTrash(_ url: URL) throws -> URL? {
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        let destination = trash.appendingPathComponent(UUID().uuidString + "-" + url.lastPathComponent)
        try FileManager.default.moveItem(at: url, to: destination)
        lock.withLock { trashed.append(url) }
        return destination
    }

    func deletePermanently(_ url: URL) throws {
        try FileManager.default.removeItem(at: url)
    }
}

func makeApp(_ url: URL, name: String, bundleID: String?, groups: [String] = []) -> InstalledApp {
    InstalledApp(url: url, name: name, bundleID: bundleID, version: "1", developer: nil, teamID: nil, size: 0,
                 installDate: nil, lastOpened: nil, isAppStore: false, isSystemProtected: false,
                 requiresAdmin: false, appGroups: groups)
}
