import XCTest
@testable import CleanWithDivz

final class SafetyGuardTests: XCTestCase {
    func testProtectedAndOutOfScopeLocations() throws {
        let tree = try TempTree()
        let home = try tree.folder("home")
        let guardian = SafetyGuard(home: home, temporaryDirectory: tree.root.appendingPathComponent("tmp"))

        XCTAssertTrue(guardian.isProtected(URL(fileURLWithPath: "/System/Library/CoreServices")))
        XCTAssertTrue(guardian.isProtected(URL(fileURLWithPath: "/usr/bin/true")))
        XCTAssertTrue(guardian.isProtected(URL(fileURLWithPath: "/Library/Preferences/x.plist")))
        XCTAssertTrue(guardian.isProtected(URL(fileURLWithPath: "/")))
        XCTAssertTrue(guardian.isProtected(URL(fileURLWithPath: "/Applications")))
        XCTAssertTrue(guardian.isProtected(home))
        XCTAssertTrue(guardian.isProtected(home.appendingPathComponent("Documents")))
        XCTAssertTrue(guardian.isProtected(home.appendingPathComponent("Library/Caches")))
        XCTAssertTrue(guardian.isProtected(home.appendingPathComponent("Library/Keychains/login.keychain-db")))
        XCTAssertTrue(guardian.isProtected(URL(fileURLWithPath: "/Volumes/External")))
        XCTAssertTrue(guardian.isProtected(URL(fileURLWithPath: "/opt/homebrew/bin/x")), "Outside allowed roots")

        XCTAssertFalse(guardian.isProtected(home.appendingPathComponent("Library/Caches/com.example.app")))
        XCTAssertFalse(guardian.isProtected(home.appendingPathComponent("Downloads/movie.mov")))
        XCTAssertFalse(guardian.isProtected(URL(fileURLWithPath: "/Applications/Some.app")))
    }

    func testPathTraversalIsNormalized() throws {
        let tree = try TempTree()
        let home = try tree.folder("home")
        let guardian = SafetyGuard(home: home)
        let sneaky = URL(fileURLWithPath: home.path + "/Downloads/../../../../System/Library")
        XCTAssertTrue(guardian.isProtected(sneaky))
    }

    func testSymlinkedParentCannotEscapeScope() throws {
        let tree = try TempTree()
        let home = try tree.folder("home")
        let outside = try tree.folder("outside")
        try tree.file("outside/victim.txt")
        _ = try tree.symlink("home/escape", to: outside.path)
        let guardian = SafetyGuard(home: home, temporaryDirectory: home.appendingPathComponent("tmp"))
        XCTAssertThrowsError(try guardian.validate(home.appendingPathComponent("escape/victim.txt")))
    }

    func testMissingItemFailsValidation() throws {
        let tree = try TempTree()
        let home = try tree.folder("home")
        let guardian = SafetyGuard(home: home)
        XCTAssertThrowsError(try guardian.validate(home.appendingPathComponent("ghost.txt"))) { error in
            XCTAssertEqual(error as? SafetyViolation, .missing(home.appendingPathComponent("ghost.txt").path))
        }
    }
}

final class FileRemovalServiceTests: XCTestCase {
    func testMovesSelectedItemsToTrashAndReportsBytes() throws {
        let tree = try TempTree()
        let home = try tree.folder("home")
        let a = try tree.file("home/Library/Caches/com.x/a.bin", bytes: 1_000)
        let b = try tree.file("home/Downloads/b.bin", bytes: 2_000)
        let keep = try tree.file("home/Downloads/keep.bin", bytes: 3_000)
        let backend = FakeTrashBackend(trash: tree.root.appendingPathComponent("FakeTrash"))
        let service = FileRemovalService(backend: backend, safety: SafetyGuard(home: home))

        let cacheFolder = a.deletingLastPathComponent()
        let outcome = service.remove([RemovalTarget(url: cacheFolder, size: 1_000), RemovalTarget(url: b, size: 2_000)], mode: .trash)
        XCTAssertEqual(outcome.removed.count, 2)
        XCTAssertTrue(outcome.failed.isEmpty)
        XCTAssertEqual(outcome.bytesRecovered, 3_000)
        XCTAssertFalse(FileManager.default.fileExists(atPath: cacheFolder.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: b.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: keep.path), "Unselected files are untouched")
        XCTAssertTrue(outcome.removed.allSatisfy { $0.trashURL != nil })
    }

    func testRefusesProtectedAndOutOfScopeTargets() throws {
        let tree = try TempTree()
        let home = try tree.folder("home")
        let outside = try tree.file("outside/file.txt")
        let backend = FakeTrashBackend(trash: tree.root.appendingPathComponent("FakeTrash"))
        // The test tree itself lives in the temp folder, so point the temp root elsewhere.
        let service = FileRemovalService(backend: backend,
                                         safety: SafetyGuard(home: home, temporaryDirectory: home.appendingPathComponent("tmp")))
        let outcome = service.remove([
            RemovalTarget(url: outside, size: 1),
            RemovalTarget(url: home, size: 1),
            RemovalTarget(url: URL(fileURLWithPath: "/System/Library"), size: 1),
        ], mode: .trash)
        XCTAssertTrue(outcome.removed.isEmpty)
        XCTAssertEqual(outcome.failed.count, 3)
        XCTAssertTrue(backend.trashed.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: outside.path))
    }

    func testNestedTargetsAreHandledOnce() throws {
        let tree = try TempTree()
        let home = try tree.folder("home")
        let parent = try tree.folder("home/Library/Caches/com.y")
        let child = try tree.file("home/Library/Caches/com.y/inner.bin")
        let backend = FakeTrashBackend(trash: tree.root.appendingPathComponent("FakeTrash"))
        let service = FileRemovalService(backend: backend, safety: SafetyGuard(home: home))
        let outcome = service.remove([RemovalTarget(url: child, size: 1), RemovalTarget(url: parent, size: 5)], mode: .trash)
        XCTAssertEqual(outcome.removed.map(\.url), [parent])
        XCTAssertTrue(outcome.failed.isEmpty)
    }

    func testPermanentDeletion() throws {
        let tree = try TempTree()
        let home = try tree.folder("home")
        let file = try tree.file("home/Downloads/gone.bin")
        let service = FileRemovalService(backend: FakeTrashBackend(trash: tree.root.appendingPathComponent("T")),
                                         safety: SafetyGuard(home: home))
        let outcome = service.remove([RemovalTarget(url: file, size: 1)], mode: .permanent)
        XCTAssertEqual(outcome.removed.count, 1)
        XCTAssertNil(outcome.removed.first?.trashURL)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testPermissionDeniedIsReportedAsPermissionError() throws {
        let tree = try TempTree()
        let home = try tree.folder("home")
        let lockedDir = try tree.folder("home/Downloads/locked")
        let file = try tree.file("home/Downloads/locked/file.bin")
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: lockedDir.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: lockedDir.path) }
        let service = FileRemovalService(backend: FakeTrashBackend(trash: tree.root.appendingPathComponent("T")),
                                         safety: SafetyGuard(home: home))
        let outcome = service.remove([RemovalTarget(url: file, size: 1)], mode: .permanent)
        XCTAssertEqual(outcome.failed.count, 1)
        XCTAssertEqual(outcome.failed.first?.isPermissionError, true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
    }

    func testProgressIsReported() throws {
        let tree = try TempTree()
        let home = try tree.folder("home")
        let files = try (0..<3).map { try tree.file("home/Downloads/f\($0)") }
        let service = FileRemovalService(backend: FakeTrashBackend(trash: tree.root.appendingPathComponent("T")),
                                         safety: SafetyGuard(home: home))
        let reported = AtomicCount()
        _ = service.remove(files.map { RemovalTarget(url: $0, size: 1) }, mode: .trash) { _ in reported.increment() }
        XCTAssertEqual(reported.value, 3)
    }
}

@MainActor
final class CleanupSelectionTests: XCTestCase {
    private func makeContext(_ tree: TempTree) throws -> FeatureContext {
        let suite = "CleanWithDivzTests-\(UUID().uuidString)"
        let settings = AppSettings(defaults: UserDefaults(suiteName: suite)!, home: tree.root)
        let history = CleanupHistoryStore(fileURL: tree.root.appendingPathComponent("history.json"))
        let remover = FileRemovalService(backend: FakeTrashBackend(trash: tree.root.appendingPathComponent("T")),
                                         safety: SafetyGuard(home: tree.root))
        return FeatureContext(settings: settings, history: history, toasts: ToastCenter(),
                              removals: RemovalCoordinator(), remover: remover, home: tree.root)
    }

    private func item(_ name: String, _ category: JunkCategory, _ size: Int64, inUse: Bool = false) -> JunkItem {
        JunkItem(url: URL(fileURLWithPath: "/tmp/\(name)"), name: name, category: category, size: size,
                 fileCount: 1, modified: nil, isInUse: inUse)
    }

    func testDefaultSelectionSkipsRunningAppCaches() throws {
        let tree = try TempTree()
        let vm = SystemJunkViewModel(context: try makeContext(tree))
        vm.load([item("a", .appCaches, 100), item("b", .userLogs, 50), item("c", .appCaches, 25, inUse: true)])
        XCTAssertEqual(vm.totalSize, 175)
        XCTAssertEqual(vm.selectedSize, 150)
        XCTAssertEqual(vm.selectedCount(of: .appCaches), 1)
    }

    func testCategorySelectionFilteringAndSearch() throws {
        let tree = try TempTree()
        let vm = SystemJunkViewModel(context: try makeContext(tree))
        vm.load([item("alpha", .appCaches, 100), item("beta", .userLogs, 50), item("gamma", .userLogs, 10)])
        vm.deselectAllVisible()
        XCTAssertEqual(vm.selectedSize, 0)
        vm.setCategory(.userLogs, selected: true)
        XCTAssertEqual(vm.selectedSize, 60)
        vm.categoryFilter = .userLogs
        XCTAssertEqual(vm.visibleItems.map(\.name), ["beta", "gamma"])
        vm.searchText = "gam"
        XCTAssertEqual(vm.visibleItems.map(\.name), ["gamma"])
        vm.sortField = .name
        vm.searchText = ""
        XCTAssertEqual(vm.visibleItems.map(\.name), ["beta", "gamma"])
    }

    func testRequestCleanPresentsReviewAndNeverDeletesDirectly() throws {
        let tree = try TempTree()
        let context = try makeContext(tree)
        let file = try tree.file("Library/Caches/com.z/data", bytes: 10)
        let vm = SystemJunkViewModel(context: context)
        vm.load([JunkItem(url: file.deletingLastPathComponent(), name: "z", category: .appCaches, size: 10,
                          fileCount: 1, modified: nil, isInUse: false)])
        vm.requestClean()
        let flow = try XCTUnwrap(context.removals.active)
        XCTAssertEqual(flow.phase, .review)
        XCTAssertEqual(flow.items.count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path), "Nothing is removed before confirmation")
    }

    func testConfirmedCleanupRemovesAndRecordsHistory() async throws {
        let tree = try TempTree()
        let context = try makeContext(tree)
        let file = try tree.file("Library/Caches/com.z/data", bytes: 10)
        let vm = SystemJunkViewModel(context: context)
        vm.load([JunkItem(url: file.deletingLastPathComponent(), name: "z", category: .appCaches, size: 10,
                          fileCount: 1, modified: nil, isInUse: false)])
        vm.requestClean()
        let flow = try XCTUnwrap(context.removals.active)
        flow.execute()
        for _ in 0..<100 {
            if case .finished = flow.phase { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        guard case .finished(let outcome) = flow.phase else { return XCTFail("Cleanup didn't finish") }
        XCTAssertEqual(outcome.removed.count, 1)
        XCTAssertTrue(vm.items.isEmpty)
        XCTAssertEqual(context.history.records.count, 1)
        XCTAssertEqual(context.history.records.first?.source, .systemJunk)
    }

    func testLargeFilesThresholdFilteringAndNoAutoSelection() throws {
        let tree = try TempTree()
        let vm = LargeFilesViewModel(context: try makeContext(tree))
        let files = [
            LargeFile(url: URL(fileURLWithPath: "/tmp/a"), name: "a", kind: .video, size: 6_000_000_000, modified: nil, isPackage: false),
            LargeFile(url: URL(fileURLWithPath: "/tmp/b"), name: "b", kind: .archive, size: 200_000_000, modified: nil, isPackage: false),
        ]
        vm.threshold = .mb100
        vm.load(files, thresholdBytes: vm.thresholdBytes)
        XCTAssertTrue(vm.selectedIDs.isEmpty)
        XCTAssertEqual(vm.visibleResults.count, 2)
        vm.threshold = .gb5
        XCTAssertEqual(vm.visibleResults.map(\.name), ["a"])
        vm.threshold = .custom
        vm.customMegabytes = 10
        XCTAssertTrue(vm.needsRescanForThreshold)
        vm.threshold = .mb100
        vm.kindFilter = .archive
        XCTAssertEqual(vm.visibleResults.map(\.name), ["b"])
    }
}

@MainActor
final class HistoryAndSettingsTests: XCTestCase {
    func testHistoryPersists() throws {
        let tree = try TempTree()
        let url = tree.root.appendingPathComponent("h/history.json")
        let store = CleanupHistoryStore(fileURL: url)
        var outcome = RemovalOutcome(mode: .trash)
        outcome.removed = [RemovedItem(url: URL(fileURLWithPath: "/tmp/x"), trashURL: nil, size: 42)]
        store.record(outcome, source: .largeFiles, summary: "test")
        let reloaded = CleanupHistoryStore(fileURL: url)
        XCTAssertEqual(reloaded.records.count, 1)
        XCTAssertEqual(reloaded.totalRecovered, 42)
        reloaded.clear()
        XCTAssertTrue(CleanupHistoryStore(fileURL: url).records.isEmpty)
    }

    func testEmptyOutcomeIsNotRecorded() throws {
        let tree = try TempTree()
        let store = CleanupHistoryStore(fileURL: tree.root.appendingPathComponent("h.json"))
        store.record(RemovalOutcome(mode: .trash), source: .systemJunk, summary: "nothing")
        XCTAssertTrue(store.records.isEmpty)
    }

    func testSettingsDefaultsAndPersistence() throws {
        let tree = try TempTree()
        let suite = "CleanWithDivzTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let settings = AppSettings(defaults: defaults, home: tree.root)
        XCTAssertTrue(settings.moveToTrash)
        XCTAssertTrue(settings.confirmBeforeCleaning)
        XCTAssertEqual(settings.largeFileThresholdMB, 100)
        XCTAssertEqual(settings.largeFileScanLocations, [tree.root.path])
        XCTAssertTrue(settings.excludedFolders.contains(tree.root.appendingPathComponent("Library").path))
        settings.largeFileThresholdMB = 750
        settings.addExcludedFolders([tree.root.appendingPathComponent("VMs")])
        let reloaded = AppSettings(defaults: defaults, home: tree.root)
        XCTAssertEqual(reloaded.largeFileThresholdMB, 750)
        XCTAssertTrue(reloaded.excludedFolders.contains(tree.root.appendingPathComponent("VMs").path))
        defaults.removePersistentDomain(forName: suite)
    }
}
