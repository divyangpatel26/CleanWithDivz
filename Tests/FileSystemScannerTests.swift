import XCTest
@testable import CleanWithDivz

final class FileSystemScannerTests: XCTestCase {
    func testSummarizeEmptyDirectory() throws {
        let tree = try TempTree()
        let empty = try tree.folder("empty")
        let summary = try FileSystemScanner.summarize(empty)
        XCTAssertEqual(summary.size, 0)
        XCTAssertEqual(summary.fileCount, 0)
        XCTAssertEqual(summary.folderCount, 0)
    }

    func testSummarizeCountsFilesFoldersAndSize() throws {
        let tree = try TempTree()
        try tree.file("a/one.bin", bytes: 10_000)
        try tree.file("a/b/two.bin", bytes: 20_000)
        try tree.file("a/b/c/three.bin", bytes: 30_000)
        let summary = try FileSystemScanner.summarize(tree.root.appendingPathComponent("a"))
        XCTAssertEqual(summary.fileCount, 3)
        XCTAssertEqual(summary.folderCount, 2)
        // Allocated size is block-rounded, so it's at least the logical size.
        XCTAssertGreaterThanOrEqual(summary.size, 60_000)
        XCTAssertLessThan(summary.size, 60_000 + 3 * 65_536)
    }

    func testSingleFileSummary() throws {
        let tree = try TempTree()
        let file = try tree.file("single.dat", bytes: 5_000)
        let summary = try FileSystemScanner.summarize(file)
        XCTAssertEqual(summary.fileCount, 1)
        XCTAssertGreaterThanOrEqual(summary.size, 5_000)
    }

    func testSymlinksAreNeverFollowed() throws {
        let tree = try TempTree()
        try tree.file("outside/huge.bin", bytes: 500_000)
        try tree.folder("scope")
        _ = try tree.symlink("scope/link", to: tree.root.appendingPathComponent("outside").path)
        let summary = try FileSystemScanner.summarize(tree.root.appendingPathComponent("scope"))
        XCTAssertLessThan(summary.size, 100_000, "Size behind a symlink must not be counted")
    }

    func testSymlinkedRootIsNotTraversed() throws {
        let tree = try TempTree()
        try tree.file("real/data.bin", bytes: 100_000)
        let link = try tree.symlink("alias", to: tree.root.appendingPathComponent("real").path)
        var visited = 0
        try FileSystemScanner.walk(link) { _ in visited += 1; return .proceed }
        XCTAssertEqual(visited, 0)
    }

    func testBrokenSymlinkIsHandled() throws {
        let tree = try TempTree()
        try tree.file("dir/ok.txt", bytes: 100)
        _ = try tree.symlink("dir/broken", to: "/nonexistent/target/\(UUID().uuidString)")
        let summary = try FileSystemScanner.summarize(tree.root.appendingPathComponent("dir"))
        XCTAssertEqual(summary.fileCount, 2) // ok.txt + the link itself (zero bytes)
    }

    func testSpecialCharactersInNames() throws {
        let tree = try TempTree()
        let names = ["spaces in name.txt", "ünïcødé ✨.txt", "quote's \"file\".txt", "emoji 🧹.bin", "#hash%percent&.txt"]
        for name in names { try tree.file("special/\(name)", bytes: 1_000) }
        var seen: [String] = []
        try FileSystemScanner.walk(tree.root.appendingPathComponent("special")) { entry in
            seen.append(entry.url.lastPathComponent)
            return .proceed
        }
        XCTAssertEqual(Set(seen), Set(names))
    }

    func testPermissionDeniedFolderIsSkippedNotFatal() throws {
        let tree = try TempTree()
        try tree.file("mixed/readable.txt", bytes: 1_000)
        try tree.file("mixed/locked/secret.txt", bytes: 1_000)
        let locked = tree.root.appendingPathComponent("mixed/locked")
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }

        let counter = ScanCounter()
        let summary = try FileSystemScanner.summarize(tree.root.appendingPathComponent("mixed"), counter: counter)
        XCTAssertEqual(summary.fileCount, 1)
        XCTAssertGreaterThan(summary.unreadable, 0)
        XCTAssertGreaterThan(counter.snapshot.errors, 0)
    }

    func testExcludedPathsAreSkipped() throws {
        let tree = try TempTree()
        try tree.file("root/keep/a.bin", bytes: 1_000)
        try tree.file("root/skip/b.bin", bytes: 1_000)
        var names: [String] = []
        let options = WalkOptions(excludedPaths: [tree.root.appendingPathComponent("root/skip").path])
        try FileSystemScanner.walk(tree.root.appendingPathComponent("root"), options: options) { entry in
            if !entry.isDirectory { names.append(entry.url.lastPathComponent) }
            return .proceed
        }
        XCTAssertEqual(names, ["a.bin"])
    }

    func testMaxDepth() throws {
        let tree = try TempTree()
        try tree.file("d/1/2/3/deep.txt")
        var deepest = 0
        try FileSystemScanner.walk(tree.root.appendingPathComponent("d"), options: WalkOptions(maxDepth: 2)) { entry in
            deepest = max(deepest, entry.url.pathComponents.count)
            return .proceed
        }
        let base = URL(fileURLWithPath: tree.root.appendingPathComponent("d").canonicalPath).pathComponents.count
        XCTAssertEqual(deepest - base, 2)
    }

    func testVeryLargeDirectory() throws {
        let tree = try TempTree()
        let dir = try tree.folder("many")
        for i in 0..<2_000 {
            try Data([1]).write(to: dir.appendingPathComponent("f\(i).txt"))
        }
        let summary = try FileSystemScanner.summarize(dir)
        XCTAssertEqual(summary.fileCount, 2_000)
    }

    func testInterruptedScanThrowsCancellation() async throws {
        let tree = try TempTree()
        let dir = try tree.folder("cancel")
        for i in 0..<3_000 { try Data([1]).write(to: dir.appendingPathComponent("f\(i)")) }
        let task = Task.detached { () -> Int in
            var count = 0
            withUnsafeCurrentTask { $0?.cancel() }
            try FileSystemScanner.walk(dir) { _ in count += 1; return .proceed }
            return count
        }
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {
            // expected
        }
    }

    func testCounterRecordsProgress() throws {
        let tree = try TempTree()
        try tree.file("p/a.bin", bytes: 4_096)
        try tree.file("p/sub/b.bin", bytes: 4_096)
        let counter = ScanCounter()
        _ = try FileSystemScanner.summarize(tree.root.appendingPathComponent("p"), counter: counter)
        XCTAssertEqual(counter.snapshot.files, 2)
        XCTAssertEqual(counter.snapshot.folders, 1)
        XCTAssertGreaterThanOrEqual(counter.snapshot.bytes, 8_192)
    }
}
