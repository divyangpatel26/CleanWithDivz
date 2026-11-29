import Foundation

enum StorageCategory: String, CaseIterable, Identifiable, Codable, Sendable {
    case applications, documents, photos, videos, audio, other, systemData

    var id: String { rawValue }

    var title: String {
        switch self {
        case .applications: "Applications"
        case .documents: "Documents"
        case .photos: "Photos"
        case .videos: "Videos"
        case .audio: "Audio"
        case .other: "Other Files"
        case .systemData: "System Data"
        }
    }

    var symbol: String {
        switch self {
        case .applications: "app.fill"
        case .documents: "doc.text.fill"
        case .photos: "photo.fill"
        case .videos: "film.fill"
        case .audio: "music.note"
        case .other: "folder.fill"
        case .systemData: "gearshape.2.fill"
        }
    }

    var explanation: String {
        switch self {
        case .systemData:
            "Space used by macOS, other users, snapshots, swap and anything this app can't read. It is the disk's used space minus everything that was measured, so it can't be broken down further."
        case .applications: "Application bundles in /Applications and ~/Applications."
        case .other: "Files in your home folder that aren't media or documents, including app data in ~/Library."
        default: "Files of this type found in your home folder."
        }
    }

    /// Categories measured by walking the filesystem (everything except the System Data remainder).
    static var measured: [StorageCategory] { allCases.filter { $0 != .systemData } }
}

struct DiskInfo: Sendable, Equatable {
    var name: String
    var total: Int64
    var available: Int64

    var used: Int64 { max(0, total - available) }
    var usedFraction: Double { total > 0 ? Double(used) / Double(total) : 0 }

    /// Reads capacity of the startup volume. "Available" matches Finder (includes purgeable space).
    static func current(for url: URL = URL(fileURLWithPath: "/")) -> DiskInfo? {
        let keys: Set<URLResourceKey> = [
            .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey, .volumeLocalizedNameKey,
        ]
        guard let values = try? url.resourceValues(forKeys: keys), let total = values.volumeTotalCapacity else {
            return nil
        }
        let important = values.volumeAvailableCapacityForImportantUsage ?? 0
        let available = important > 0 ? important : Int64(values.volumeAvailableCapacity ?? 0)
        return DiskInfo(name: values.volumeLocalizedName ?? "Macintosh HD", total: Int64(total), available: available)
    }
}

struct FolderUsage: Identifiable, Sendable, Equatable {
    var id: URL { url }
    let url: URL
    let name: String
    let size: Int64
}

struct StorageBreakdown: Sendable, Equatable {
    var measured: [StorageCategory: Int64]
    var disk: DiskInfo
    var filesScanned: Int
    var unreadableItems: Int
    var topFolders: [FolderUsage]
    var date: Date

    var attributedBytes: Int64 { StorageCategory.measured.reduce(0) { $0 + (measured[$1] ?? 0) } }

    /// Used space that could not be attributed to a measured category.
    var systemDataBytes: Int64 { max(0, disk.used - attributedBytes) }

    func bytes(for category: StorageCategory) -> Int64 {
        category == .systemData ? systemDataBytes : (measured[category] ?? 0)
    }

    func fraction(for category: StorageCategory) -> Double {
        disk.total > 0 ? Double(bytes(for: category)) / Double(disk.total) : 0
    }
}

/// One item in a Space Lens level.
struct FolderNode: Identifiable, Hashable, Sendable {
    var id: URL { url }
    let url: URL
    let name: String
    let isDirectory: Bool
    let isPackage: Bool
    let isSymlink: Bool
    let size: Int64
    let fileCount: Int
    let folderCount: Int
    let modified: Date?
    let dominantKind: FileKind
    let unreadable: Int

    var sortDate: Date { modified ?? .distantPast }
}

struct FolderLevel: Sendable, Equatable {
    let url: URL
    let children: [FolderNode]
    let totalSize: Int64
    let fileCount: Int
    let folderCount: Int
    let modified: Date?
    let kindBreakdown: [FileKind: Int64]
    let unreadable: Int
}
