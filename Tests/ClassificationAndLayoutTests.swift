import XCTest
@testable import CleanWithDivz

final class FileKindTests: XCTestCase {
    func testCommonExtensions() {
        XCTAssertEqual(FileKind.classify(extension: "mp4"), .video)
        XCTAssertEqual(FileKind.classify(extension: "MOV"), .video)
        XCTAssertEqual(FileKind.classify(extension: "mp3"), .audio)
        XCTAssertEqual(FileKind.classify(extension: "jpg"), .image)
        XCTAssertEqual(FileKind.classify(extension: "heic"), .image)
        XCTAssertEqual(FileKind.classify(extension: "pdf"), .document)
        XCTAssertEqual(FileKind.classify(extension: "docx"), .document)
        XCTAssertEqual(FileKind.classify(extension: "zip"), .archive)
        XCTAssertEqual(FileKind.classify(extension: "dmg"), .diskImage)
        XCTAssertEqual(FileKind.classify(extension: "swift"), .code)
        XCTAssertEqual(FileKind.classify(extension: "app"), .application)
        XCTAssertEqual(FileKind.classify(extension: "photoslibrary"), .image)
        XCTAssertEqual(FileKind.classify(extension: ""), .other)
        XCTAssertEqual(FileKind.classify(extension: "qqqzzz"), .other)
    }

    func testStorageCategoryMapping() {
        XCTAssertEqual(FileKind.video.storageCategory, .videos)
        XCTAssertEqual(FileKind.image.storageCategory, .photos)
        XCTAssertEqual(FileKind.code.storageCategory, .documents)
        XCTAssertEqual(FileKind.archive.storageCategory, .other)
        XCTAssertEqual(FileKind.application.storageCategory, .applications)
    }

    func testCachedClassificationMatches() {
        var cache: [String: FileKind] = [:]
        XCTAssertEqual(FileKind.classify(extension: "png", cache: &cache), .image)
        XCTAssertEqual(cache["png"], .image)
        XCTAssertEqual(FileKind.classify(extension: "png", cache: &cache), .image)
    }
}

final class StorageModelTests: XCTestCase {
    func testSystemDataIsUnattributedRemainder() {
        let disk = DiskInfo(name: "Test", total: 1_000, available: 400) // used 600
        let breakdown = StorageBreakdown(measured: [.documents: 100, .videos: 150, .applications: 50],
                                         disk: disk, filesScanned: 0, unreadableItems: 0, topFolders: [], date: Date())
        XCTAssertEqual(disk.used, 600)
        XCTAssertEqual(breakdown.attributedBytes, 300)
        XCTAssertEqual(breakdown.systemDataBytes, 300)
        XCTAssertEqual(breakdown.bytes(for: .systemData), 300)
        XCTAssertEqual(breakdown.fraction(for: .documents), 0.1, accuracy: 0.0001)
    }

    func testSystemDataNeverNegative() {
        let disk = DiskInfo(name: "Test", total: 1_000, available: 900)
        let breakdown = StorageBreakdown(measured: [.documents: 500], disk: disk, filesScanned: 0,
                                         unreadableItems: 0, topFolders: [], date: Date())
        XCTAssertEqual(breakdown.systemDataBytes, 0)
    }

    func testCurrentDiskInfoIsReal() throws {
        let disk = try XCTUnwrap(DiskInfo.current())
        XCTAssertGreaterThan(disk.total, 0)
        XCTAssertLessThanOrEqual(disk.available, disk.total)
        XCTAssertEqual(disk.used + disk.available, disk.total)
    }

    func testStorageAnalysisClassifiesHomeFiles() async throws {
        let tree = try TempTree()
        let home = try tree.folder("home")
        try tree.file("home/Movies/clip.mp4", bytes: 300_000)
        try tree.file("home/Pictures/photo.jpg", bytes: 200_000)
        try tree.file("home/Documents/report.pdf", bytes: 100_000)
        try tree.file("home/Music/song.mp3", bytes: 50_000)
        try tree.app("home/Applications/Tool.app", bundleID: "com.example.tool", payload: 80_000)
        try tree.file("home/Documents/huge.mov", bytes: 2_000_000)
        try tree.file("home/.hidden/huge.bin", bytes: 2_000_000)
        try tree.file("home/Library/Caches/huge.bin", bytes: 2_000_000)

        let service = StorageAnalysisService(home: home, applicationRoots: [], largeFileThreshold: 1_000_000,
                                             largeFileExclusions: [home.appendingPathComponent("Library")])
        let result = try await service.analyze(disk: DiskInfo(name: "T", total: 100_000_000, available: 50_000_000))
        let b = result.breakdown
        XCTAssertGreaterThanOrEqual(b.bytes(for: .videos), 2_300_000)
        XCTAssertGreaterThanOrEqual(b.bytes(for: .photos), 200_000)
        XCTAssertGreaterThanOrEqual(b.bytes(for: .documents), 100_000)
        XCTAssertGreaterThanOrEqual(b.bytes(for: .audio), 50_000)
        XCTAssertGreaterThanOrEqual(b.bytes(for: .applications), 80_000)
        XCTAssertEqual(result.largeFiles.map(\.name), ["huge.mov"], "Hidden and excluded files are not large-file suggestions")
        XCTAssertTrue(b.topFolders.contains { $0.name == "Documents" })
    }
}

final class TreemapLayoutTests: XCTestCase {
    func testAreasAreProportionalAndFitBounds() {
        let bounds = CGRect(x: 0, y: 0, width: 600, height: 400)
        let items: [(id: String, value: Double)] = [("a", 60), ("b", 25), ("c", 10), ("d", 5)]
        let rects = TreemapLayout.squarify(items, in: bounds)
        XCTAssertEqual(rects.count, 4)
        let totalArea = bounds.width * bounds.height
        for item in items {
            let rect = try! XCTUnwrap(rects[item.id])
            XCTAssertEqual(Double(rect.width * rect.height), item.value / 100 * Double(totalArea), accuracy: 1)
            XCTAssertTrue(bounds.insetBy(dx: -0.5, dy: -0.5).contains(rect))
        }
        XCTAssertGreaterThan(rects["a"]!.width * rects["a"]!.height, rects["b"]!.width * rects["b"]!.height)
    }

    func testIgnoresZeroValuesAndEmptyBounds() {
        XCTAssertTrue(TreemapLayout.squarify([(id: 1, value: 0)], in: CGRect(x: 0, y: 0, width: 10, height: 10)).isEmpty)
        XCTAssertTrue(TreemapLayout.squarify([(id: 1, value: 5)], in: .zero).isEmpty)
    }
}

final class FolderAnalyzerTests: XCTestCase {
    func testLevelListsChildrenWithRecursiveSizes() async throws {
        let tree = try TempTree()
        try tree.file("lens/big/a.mp4", bytes: 400_000)
        try tree.file("lens/big/nested/b.mp4", bytes: 400_000)
        try tree.file("lens/small/c.txt", bytes: 1_000)
        try tree.file("lens/loose.pdf", bytes: 50_000)
        let level = try await FolderAnalyzer().analyze(tree.root.appendingPathComponent("lens"))
        XCTAssertEqual(level.children.map(\.name), ["big", "loose.pdf", "small"])
        let big = try XCTUnwrap(level.children.first)
        XCTAssertEqual(big.fileCount, 2)
        XCTAssertEqual(big.folderCount, 1)
        XCTAssertEqual(big.dominantKind, .video)
        XCTAssertEqual(level.fileCount, 4)
        XCTAssertGreaterThanOrEqual(level.totalSize, 851_000)
        XCTAssertGreaterThan(level.kindBreakdown[.video] ?? 0, 0)
    }

    func testUnreadableFolderThrows() async throws {
        do {
            _ = try await FolderAnalyzer().analyze(URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)"))
            XCTFail("Expected error")
        } catch is ScanError {
            // expected
        }
    }
}
