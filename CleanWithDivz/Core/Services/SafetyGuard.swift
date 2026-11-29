import Foundation

enum SafetyViolation: LocalizedError, Equatable {
    case notFileURL
    case outsideAllowedScope(String)
    case protectedLocation(String)
    case readOnlyVolume(String)
    case missing(String)

    var errorDescription: String? {
        switch self {
        case .notFileURL: "Not a local file."
        case .outsideAllowedScope: "This location is outside the folders CleanWithDivz is allowed to clean."
        case .protectedLocation: "This is a protected location and is never removed."
        case .readOnlyVolume: "This item is on the read-only macOS system volume and is protected by System Integrity Protection."
        case .missing: "The item no longer exists."
        }
    }
}

/// Last line of defence before anything is moved to the Trash or deleted.
///
/// Every removal request is validated here regardless of which feature produced it.
struct SafetyGuard: Sendable {
    let home: String
    let allowedRoots: [String]
    let protectedExact: Set<String>
    let protectedPrefixes: [String]

    /// System locations that are never touched (and never offered for removal).
    static let systemPrefixes = [
        "/System", "/usr", "/bin", "/sbin", "/etc", "/dev", "/cores", "/Library",
        "/private/etc", "/private/var/db", "/private/var/vm", "/private/var/root", "/var/db", "/var/vm",
    ]

    init(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        temporaryDirectory: URL = URL(fileURLWithPath: NSTemporaryDirectory()),
        additionalAllowedRoots: [URL] = []
    ) {
        let homePath = home.standardizedFileURL.path
        self.home = homePath
        let temp = temporaryDirectory.standardizedFileURL.path
        var roots = [homePath, "/Applications", "/Users/Shared", "/Volumes", temp]
        // NSTemporaryDirectory may be reported with or without the /private prefix.
        if temp.hasPrefix("/private/") { roots.append(String(temp.dropFirst("/private".count))) }
        else if temp.hasPrefix("/var/") { roots.append("/private" + temp) }
        roots += additionalAllowedRoots.map { $0.standardizedFileURL.path }
        allowedRoots = roots.map { $0.hasSuffix("/") && $0.count > 1 ? String($0.dropLast()) : $0 }

        let lib = homePath + "/Library"
        let essentialHomeFolders = [
            "", "/Library", "/Desktop", "/Documents", "/Downloads", "/Movies", "/Music", "/Pictures",
            "/Public", "/Applications", "/.Trash",
        ].map { homePath + $0 }
        let essentialLibraryFolders = [
            "Caches", "Application Support", "Preferences", "Preferences/ByHost", "Containers", "Group Containers",
            "Logs", "Logs/DiagnosticReports", "Developer", "Developer/Xcode", "Developer/Xcode/DerivedData",
            "LaunchAgents", "Saved Application State", "HTTPStorages", "WebKit", "Cookies", "Application Scripts",
            "Mobile Documents", "CloudStorage",
        ].map { lib + "/" + $0 }
        protectedExact = Set(
            ["/", "/Applications", "/Applications/Utilities", "/Users", "/Users/Shared", "/Volumes", "/private", "/var", "/tmp", "/private/tmp"]
                + allowedRoots + essentialHomeFolders + essentialLibraryFolders
        )
        protectedPrefixes = Self.systemPrefixes + [
            "Keychains", "Mail", "Messages", "Accounts", "Calendars", "Safari", "Photos",
            "Application Support/com.apple.TCC", "Application Support/AddressBook",
            "Application Support/MobileSync", "Group Containers/group.com.apple.notes",
        ].map { lib + "/" + $0 }
    }

    func validate(_ url: URL) throws {
        guard url.isFileURL else { throw SafetyViolation.notFileURL }
        let path = Self.normalize(url.standardizedFileURL.path)
        try check(path)

        // A symlinked parent must not redirect us outside the allowed scope.
        let parent = url.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL.path
        let resolved = Self.normalize(parent + "/" + url.lastPathComponent)
        if resolved != path { try check(resolved) }

        guard url.existsWithoutFollowingLinks else { throw SafetyViolation.missing(path) }
        if let readOnly = try? url.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly, readOnly {
            throw SafetyViolation.readOnlyVolume(path)
        }
    }

    /// Whether a path is protected without touching the filesystem (used to filter scan results).
    func isProtected(_ url: URL) -> Bool {
        (try? check(Self.normalize(url.standardizedFileURL.path))) == nil
    }

    private func check(_ path: String) throws {
        if protectedExact.contains(path) { throw SafetyViolation.protectedLocation(path) }
        if protectedPrefixes.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) {
            throw SafetyViolation.protectedLocation(path)
        }
        guard allowedRoots.contains(where: { path.hasPrefix($0 + "/") }) else {
            throw SafetyViolation.outsideAllowedScope(path)
        }
        // Never a volume root such as /Volumes/External.
        if path.hasPrefix("/Volumes/"), path.split(separator: "/").count < 3 {
            throw SafetyViolation.protectedLocation(path)
        }
    }

    private static func normalize(_ path: String) -> String {
        path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }
}
