import CoreServices
import Foundation
import Security

/// Discovers installed applications by reading their bundles directly from disk.
struct AppDiscoveryService: Sendable {
    var searchRoots: [URL]
    var excludedBundleIDs: Set<String> = []

    static func defaultRoots(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [URL] {
        [URL(fileURLWithPath: "/Applications", isDirectory: true),
         home.appendingPathComponent("Applications", isDirectory: true)]
    }

    /// Locates `.app` bundles (up to three folders deep, e.g. /Applications/Vendor/Tool.app).
    func locateBundles() throws -> [URL] {
        var bundles: [URL] = []
        var seen = Set<String>()
        for root in searchRoots where root.existsWithoutFollowingLinks {
            try FileSystemScanner.walk(root, options: WalkOptions(skipHidden: true, skipPackageDescendants: true, maxDepth: 3)) { entry in
                guard entry.isDirectory else { return .proceed }
                if entry.url.pathExtension.lowercased() == "app" {
                    if seen.insert(entry.url.standardizedFileURL.path).inserted { bundles.append(entry.url) }
                    return .skipDescendants
                }
                return entry.isPackage ? .skipDescendants : .proceed
            }
        }
        return bundles
    }

    func discover(counter: ScanCounter? = nil) async throws -> [InstalledApp] {
        let bundles = try locateBundles()
        let step = 1.0 / Double(max(bundles.count, 1))
        let excluded = excludedBundleIDs
        let apps = try await bundles.concurrentMap(maxConcurrency: 6) { url -> InstalledApp? in
            defer { counter?.advanceFraction(by: step) }
            guard var app = Self.readApp(at: url) else { return nil }
            if let id = app.bundleID, excluded.contains(id) { return nil }
            app.size = try FileSystemScanner.summarize(url, counter: counter).size
            return app
        }
        return apps.compactMap { $0 }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Reads metadata of a single bundle. `size` is left at 0 (computed separately).
    static func readApp(at url: URL) -> InstalledApp? {
        let plistURL = url.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plistURL),
              let info = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
        else { return nil }

        let bundleID = info["CFBundleIdentifier"] as? String
        let version = (info["CFBundleShortVersionString"] as? String) ?? (info["CFBundleVersion"] as? String)
        let copyright = info["NSHumanReadableCopyright"] as? String
        let signing = signingInfo(for: url)
        let developer = signing.developer ?? copyright.flatMap(developerName(fromCopyright:))
            ?? (bundleID?.hasPrefix("com.apple.") == true ? "Apple" : nil)

        let values = try? url.resourceValues(forKeys: [.addedToDirectoryDateKey, .creationDateKey, .volumeIsReadOnlyKey])
        let isReadOnlyVolume = values?.volumeIsReadOnly ?? false
        let fm = FileManager.default
        let requiresAdmin = !fm.isWritableFile(atPath: url.deletingLastPathComponent().path)
            || !fm.isWritableFile(atPath: url.path)

        return InstalledApp(
            url: url,
            name: url.deletingPathExtension().lastPathComponent,
            bundleID: bundleID,
            version: version,
            developer: developer,
            teamID: signing.teamID,
            size: 0,
            installDate: values?.addedToDirectoryDate ?? values?.creationDate,
            lastOpened: lastUsedDate(for: url),
            isAppStore: fm.fileExists(atPath: url.appendingPathComponent("Contents/_MASReceipt/receipt").path),
            isSystemProtected: isReadOnlyVolume || (bundleID?.hasPrefix("com.apple.") == true && url.path.hasPrefix("/System/")),
            requiresAdmin: requiresAdmin,
            appGroups: signing.appGroups
        )
    }

    struct SigningInfo: Sendable {
        var developer: String?
        var teamID: String?
        var appGroups: [String] = []
    }

    /// Reads the code signature (no validation, so it's fast) for developer name, team and app groups.
    static func signingInfo(for url: URL) -> SigningInfo {
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &staticCode) == errSecSuccess, let code = staticCode else {
            return SigningInfo()
        }
        var rawInfo: CFDictionary?
        let flags = SecCSFlags(rawValue: UInt32(kSecCSSigningInformation))
        guard SecCodeCopySigningInformation(code, flags, &rawInfo) == errSecSuccess,
              let info = rawInfo as? [String: Any] else { return SigningInfo() }

        var result = SigningInfo()
        result.teamID = info[kSecCodeInfoTeamIdentifier as String] as? String
        if let certificates = info[kSecCodeInfoCertificates as String] as? [SecCertificate], let leaf = certificates.first {
            var commonName: CFString?
            if SecCertificateCopyCommonName(leaf, &commonName) == errSecSuccess, let name = commonName as String? {
                result.developer = developerName(fromCertificate: name)
            }
        }
        if let entitlements = info[kSecCodeInfoEntitlementsDict as String] as? [String: Any],
           let groups = entitlements["com.apple.security.application-groups"] as? [String] {
            result.appGroups = groups
        }
        return result
    }

    static func developerName(fromCertificate commonName: String) -> String? {
        if commonName == "Software Signing" || commonName == "Apple Code Signing Certification Authority" { return "Apple" }
        if commonName.hasPrefix("Apple Mac OS Application Signing") || commonName.hasPrefix("Apple iPhone OS Application Signing") {
            return nil // Mac App Store re-signs apps; fall back to the copyright string.
        }
        var name = commonName
        for prefix in ["Developer ID Application: ", "Apple Development: ", "Apple Distribution: ",
                       "Mac Developer: ", "3rd Party Mac Developer Application: ", "Mac App Distribution: "]
        where name.hasPrefix(prefix) {
            name.removeFirst(prefix.count)
        }
        if name.hasSuffix(")"), let open = name.range(of: " (", options: .backwards) {
            name = String(name[..<open.lowerBound])
        }
        name = name.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }

    static func developerName(fromCopyright copyright: String) -> String? {
        var text = copyright.replacingOccurrences(
            of: #"(?i)copyright|©|\(c\)|all rights reserved\.?|\d{4}\s*[-–]\s*\d{4}|\d{4}"#,
            with: " ", options: .regularExpression)
        text = text.components(separatedBy: .newlines).first ?? text
        text = text.trimmingCharacters(in: CharacterSet.whitespaces.union(.punctuationCharacters))
        text = text.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
        guard !text.isEmpty, text.count <= 60 else { return nil }
        return text
    }

    static func lastUsedDate(for url: URL) -> Date? {
        guard let item = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL) else { return nil }
        return MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
    }
}
