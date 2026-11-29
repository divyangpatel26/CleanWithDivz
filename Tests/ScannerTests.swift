import XCTest
@testable import CleanWithDivz

final class JunkScannerTests: XCTestCase {
    func testFindsCachesLogsAndRespectsProtectionAndAge() async throws {
        let tree = try TempTree()
        let home = try tree.folder("home")
        let old = Date().addingTimeInterval(-30 * 86_400)
        try tree.file("home/Library/Caches/com.example.app/data.bin", bytes: 10_000)
        try tree.file("home/Library/Caches/com.apple.HomeKit/state.db", bytes: 10_000)   // protected
        try tree.file("home/Library/Caches/com.example.running/x.bin", bytes: 10_000)
        try tree.file("home/Library/Caches/Google/Chrome/cache.bin", bytes: 20_000)      // browser
        try tree.file("home/Library/Logs/SomeApp/log.txt", bytes: 5_000)
        try tree.file("home/Library/Logs/DiagnosticReports/old.ips", bytes: 3_000, modified: old)
        try tree.file("home/Library/Logs/DiagnosticReports/new.ips", bytes: 3_000)
        try tree.file("home/Library/Developer/Xcode/DerivedData/MyApp-abcdefghijklmnopqrstuv/build.o", bytes: 8_000)
        try tree.file("tmp/old-item/file", bytes: 2_000, modified: old)
        try FileManager.default.setAttributes([.modificationDate: old],
                                              ofItemAtPath: tree.root.appendingPathComponent("tmp/old-item").path)
        try tree.file("tmp/fresh-item", bytes: 2_000)

        var scanner = JunkScanner(locations: JunkScanner.defaultLocations(
            home: home, temporaryDirectory: tree.root.appendingPathComponent("tmp"), diagnosticAgeDays: 7, tempAgeDays: 3))
        scanner.runningBundleIDs = ["com.example.running"]
        let items = try await scanner.scan()
        let byName = Dictionary(items.map { ($0.url.lastPathComponent, $0) }, uniquingKeysWith: { a, _ in a })

        XCTAssertEqual(byName["com.example.app"]?.category, .appCaches)
        XCTAssertNil(byName["com.apple.HomeKit"], "Protected caches are never listed")
        XCTAssertEqual(byName["com.example.running"]?.isInUse, true)
        XCTAssertEqual(byName["Google"]?.category, .browserCaches)
        XCTAssertEqual(byName["Google"]?.name, "Google Chrome Cache")
        XCTAssertEqual(byName["SomeApp"]?.category, .userLogs)
        XCTAssertNotNil(byName["old.ips"])
        XCTAssertNil(byName["new.ips"], "Recent diagnostic reports are kept")
        XCTAssertEqual(byName["MyApp-abcdefghijklmnopqrstuv"]?.name, "MyApp (DerivedData)")
        XCTAssertNotNil(byName["old-item"])
        XCTAssertNil(byName["fresh-item"], "Recently modified temp files are kept")
        XCTAssertNil(byName["DiagnosticReports"], "The reports folder itself is not a log item")
        XCTAssertEqual(items.map(\.size), items.map(\.size).sorted(by: >))
    }

    func testMissingLocationsProduceNoItems() async throws {
        let tree = try TempTree()
        let scanner = JunkScanner(locations: JunkScanner.defaultLocations(
            home: tree.root.appendingPathComponent("nope"), temporaryDirectory: tree.root.appendingPathComponent("nope2"),
            diagnosticAgeDays: 0, tempAgeDays: 1))
        let items = try await scanner.scan()
        XCTAssertTrue(items.isEmpty)
    }
}

final class LargeFileScannerTests: XCTestCase {
    func testThresholdExclusionsBundlesAndPackages() async throws {
        let tree = try TempTree()
        try tree.file("scan/movie.mov", bytes: 600_000)
        try tree.file("scan/small.txt", bytes: 1_000)
        try tree.file("scan/excluded/huge.bin", bytes: 900_000)
        try tree.file("scan/.hidden.bin", bytes: 900_000)
        try tree.app("scan/Big.app", bundleID: "com.example.big", payload: 900_000)
        try tree.file("scan/Library.photoslibrary/originals/a.jpg", bytes: 400_000)
        try tree.file("scan/Library.photoslibrary/originals/b.jpg", bytes: 400_000)

        let scanner = LargeFileScanner(roots: [tree.root.appendingPathComponent("scan")],
                                       excluded: [tree.root.appendingPathComponent("scan/excluded")],
                                       minimumSize: 500_000)
        let files = try await scanner.scan()
        let names = Set(files.map(\.name))
        XCTAssertEqual(names, ["movie.mov", "Library.photoslibrary"])
        XCTAssertEqual(files.first { $0.isPackage }?.kind, .image)
        XCTAssertEqual(files.first { $0.name == "movie.mov" }?.kind, .video)
    }

    func testHiddenFilesWhenEnabled() async throws {
        let tree = try TempTree()
        try tree.file("scan/.hidden.bin", bytes: 600_000)
        let scanner = LargeFileScanner(roots: [tree.root.appendingPathComponent("scan")], excluded: [],
                                       minimumSize: 500_000, includeHidden: true)
        let files = try await scanner.scan()
        XCTAssertEqual(files.map(\.name), [".hidden.bin"])
    }

    func testMultipleAndNestedRootsAreDeduplicated() async throws {
        let tree = try TempTree()
        try tree.file("a/x.bin", bytes: 600_000)
        try tree.file("a/b/y.bin", bytes: 600_000)
        try tree.file("c/z.bin", bytes: 600_000)
        let roots = [tree.root.appendingPathComponent("a"), tree.root.appendingPathComponent("a/b"),
                     tree.root.appendingPathComponent("c")]
        XCTAssertEqual(LargeFileScanner.normalizedRoots(roots).count, 2)
        let files = try await LargeFileScanner(roots: roots, excluded: [], minimumSize: 500_000).scan()
        XCTAssertEqual(files.count, 3)
    }

    func testThresholdPresets() {
        XCTAssertEqual(SizeThreshold.mb100.megabytes, 100)
        XCTAssertEqual(SizeThreshold.gb5.megabytes, 5_000)
        XCTAssertEqual(SizeThreshold.matching(megabytes: 500), .mb500)
        XCTAssertEqual(SizeThreshold.matching(megabytes: 250), .custom)
    }
}

final class AppDiscoveryTests: XCTestCase {
    func testDiscoversBundlesWithMetadataAndSize() async throws {
        let tree = try TempTree()
        let apps = try tree.folder("Applications")
        try tree.app("Applications/Alpha.app", bundleID: "com.example.alpha", version: "2.3", payload: 50_000)
        try tree.app("Applications/Vendor/Beta.app", bundleID: "com.example.beta")
        try tree.app("Applications/Self.app", bundleID: "com.example.self")
        try tree.file("Applications/NotAnApp.txt")

        let service = AppDiscoveryService(searchRoots: [apps], excludedBundleIDs: ["com.example.self"])
        let found = try await service.discover()
        XCTAssertEqual(found.map(\.name), ["Alpha", "Beta"])
        let alpha = try XCTUnwrap(found.first)
        XCTAssertEqual(alpha.bundleID, "com.example.alpha")
        XCTAssertEqual(alpha.version, "2.3")
        XCTAssertEqual(alpha.developer, "Example Corp")
        XCTAssertGreaterThanOrEqual(alpha.size, 50_000)
        XCTAssertFalse(alpha.isSystemProtected)
        XCTAssertFalse(alpha.isAppStore)
    }

    func testInvalidBundleIsIgnored() throws {
        let tree = try TempTree()
        let broken = try tree.folder("Broken.app/Contents")
        XCTAssertNil(AppDiscoveryService.readApp(at: broken.deletingLastPathComponent()))
    }

    func testDeveloperNameParsing() {
        XCTAssertEqual(AppDiscoveryService.developerName(fromCertificate: "Developer ID Application: Acme Inc. (ABCDE12345)"), "Acme Inc.")
        XCTAssertEqual(AppDiscoveryService.developerName(fromCertificate: "Software Signing"), "Apple")
        XCTAssertNil(AppDiscoveryService.developerName(fromCertificate: "Apple Mac OS Application Signing"))
        XCTAssertEqual(AppDiscoveryService.developerName(fromCopyright: "Copyright © 2019-2024 Foo Labs. All rights reserved."), "Foo Labs")
    }

    func testRealApplicationsFolderIsReadable() throws {
        let apps = try AppDiscoveryService(searchRoots: [URL(fileURLWithPath: "/System/Applications")]).locateBundles()
        XCTAssertFalse(apps.isEmpty)
    }
}

final class AssociatedFilesFinderTests: XCTestCase {
    func testFindsReliableMatchesOnly() throws {
        let tree = try TempTree()
        let lib = try tree.folder("Library")
        try tree.file("Library/Application Support/com.acme.editor/db.sqlite", bytes: 10_000)
        try tree.file("Library/Caches/com.acme.editor/cache.bin", bytes: 10_000)
        try tree.file("Library/Caches/com.acme.editor.ShipIt/update.zip", bytes: 10_000)
        try tree.file("Library/Preferences/com.acme.editor.plist", bytes: 500)
        try tree.file("Library/Preferences/ByHost/com.acme.editor.1234-5678.plist", bytes: 500)
        try tree.file("Library/Saved Application State/com.acme.editor.savedState/data", bytes: 500)
        try tree.file("Library/Application Support/Acme Editor/settings.json", bytes: 500)
        try tree.file("Library/Group Containers/TEAM123.com.acme.shared/data", bytes: 500)
        try tree.file("Library/Group Containers/group.com.acme.editor/data", bytes: 500)
        // Owned by a more specific installed app.
        try tree.file("Library/Caches/com.acme.editor.helper/x", bytes: 500)
        // Unrelated.
        try tree.file("Library/Caches/com.acme.other/x", bytes: 500)
        try tree.file("Library/Application Support/Acme/x", bytes: 500)

        let editor = makeApp(tree.root.appendingPathComponent("Acme Editor.app"), name: "Acme Editor",
                             bundleID: "com.acme.editor", groups: ["TEAM123.com.acme.shared"])
        let helper = makeApp(tree.root.appendingPathComponent("Helper.app"), name: "Acme Helper",
                             bundleID: "com.acme.editor.helper")
        let sibling = makeApp(tree.root.appendingPathComponent("Sibling.app"), name: "Sibling",
                              bundleID: "com.acme.sibling", groups: ["TEAM123.com.acme.shared"])

        let finder = AssociatedFilesFinder(library: lib, installedApps: [editor, helper, sibling])
        let files = finder.find(for: editor)
        let names = Set(files.map(\.url.lastPathComponent))
        XCTAssertTrue(names.isSuperset(of: [
            "com.acme.editor", "com.acme.editor.ShipIt", "com.acme.editor.plist", "com.acme.editor.1234-5678.plist",
            "com.acme.editor.savedState", "Acme Editor", "TEAM123.com.acme.shared", "group.com.acme.editor",
        ]))
        XCTAssertFalse(names.contains("com.acme.editor.helper"))
        XCTAssertFalse(names.contains("com.acme.other"))
        XCTAssertFalse(names.contains("Acme"))
        XCTAssertEqual(files.first { $0.url.lastPathComponent == "TEAM123.com.acme.shared" }?.isShared, true)
        XCTAssertEqual(files.first { $0.url.lastPathComponent == "group.com.acme.editor" }?.isShared, false)
        XCTAssertEqual(files.filter { $0.url.lastPathComponent == "com.acme.editor" }.count, 2) // App Support + Caches
    }

    func testAppWithoutBundleIDOnlyMatchesByName() throws {
        let tree = try TempTree()
        let lib = try tree.folder("Library")
        try tree.file("Library/Caches/Gizmo/x", bytes: 100)
        let app = makeApp(tree.root.appendingPathComponent("Gizmo.app"), name: "Gizmo", bundleID: nil)
        let files = AssociatedFilesFinder(library: lib, installedApps: [app]).find(for: app)
        XCTAssertEqual(files.map(\.url.lastPathComponent), ["Gizmo"])
    }

    func testTotalSizesExcludeShared() async throws {
        let tree = try TempTree()
        let lib = try tree.folder("Library")
        try tree.file("Library/Caches/com.a.app/x", bytes: 10_000)
        let app = makeApp(tree.root.appendingPathComponent("A.app"), name: "A app", bundleID: "com.a.app")
        let sizes = try await AssociatedFilesFinder.totalSizes(for: [app], library: lib)
        XCTAssertGreaterThanOrEqual(sizes[app.id] ?? 0, 10_000)
    }
}
