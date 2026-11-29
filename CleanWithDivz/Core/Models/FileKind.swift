import Foundation
import UniformTypeIdentifiers

/// Coarse file type used for filtering, colouring and storage categorisation.
enum FileKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case video, audio, image, document, archive, diskImage, application, code, other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .video: "Videos"
        case .audio: "Audio"
        case .image: "Images"
        case .document: "Documents"
        case .archive: "Archives"
        case .diskImage: "Disk Images"
        case .application: "Applications"
        case .code: "Code"
        case .other: "Other"
        }
    }

    var symbol: String {
        switch self {
        case .video: "film"
        case .audio: "waveform"
        case .image: "photo"
        case .document: "doc.text"
        case .archive: "archivebox"
        case .diskImage: "externaldrive"
        case .application: "app"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .other: "doc"
        }
    }

    var storageCategory: StorageCategory {
        switch self {
        case .video: .videos
        case .audio: .audio
        case .image: .photos
        case .document, .code: .documents
        case .application: .applications
        case .archive, .diskImage, .other: .other
        }
    }

    private static let diskImageExtensions: Set<String> = [
        "dmg", "iso", "sparseimage", "sparsebundle", "img", "vmdk", "qcow2", "vdi", "hdd", "toast", "cdr",
    ]
    private static let archiveExtensions: Set<String> = [
        "zip", "rar", "7z", "tar", "gz", "tgz", "xz", "bz2", "zst", "pkg", "mpkg", "xip", "cpio", "lz4",
    ]
    private static let documentExtensions: Set<String> = [
        "pdf", "doc", "docx", "pages", "numbers", "key", "xls", "xlsx", "ppt", "pptx", "epub", "rtf",
        "txt", "md", "csv", "odt", "ods", "odp",
    ]
    private static let packageKinds: [String: FileKind] = [
        "photoslibrary": .image, "photolibrary": .image, "aplibrary": .image,
        "fcpbundle": .video, "imovielibrary": .video, "tvlibrary": .video, "fcpx": .video,
        "musiclibrary": .audio, "band": .audio, "logicx": .audio,
        "app": .application,
    ]

    /// Classifies a file by its extension. Prefer `classify(extension:cache:)` in tight loops.
    static func classify(_ url: URL) -> FileKind {
        classify(extension: url.pathExtension)
    }

    static func classify(extension rawExtension: String) -> FileKind {
        let ext = rawExtension.lowercased()
        guard !ext.isEmpty else { return .other }
        if let known = packageKinds[ext] { return known }
        if diskImageExtensions.contains(ext) { return .diskImage }
        if archiveExtensions.contains(ext) { return .archive }
        if documentExtensions.contains(ext) { return .document }
        guard let type = UTType(filenameExtension: ext) else { return .other }
        if type.conforms(to: .movie) || type.conforms(to: .video) { return .video }
        if type.conforms(to: .audio) { return .audio }
        if type.conforms(to: .image) { return .image }
        if type.conforms(to: .applicationBundle) || type.conforms(to: .application) { return .application }
        if type.conforms(to: .diskImage) { return .diskImage }
        if type.conforms(to: .archive) { return .archive }
        if type.conforms(to: .sourceCode) || type.conforms(to: .script) { return .code }
        if type.conforms(to: .text) || type.conforms(to: .pdf) || type.conforms(to: .presentation)
            || type.conforms(to: .spreadsheet) || type.conforms(to: .compositeContent) {
            return .document
        }
        return .other
    }

    /// Classification memoised per extension — UTType lookups are comparatively expensive.
    static func classify(extension ext: String, cache: inout [String: FileKind]) -> FileKind {
        if let hit = cache[ext] { return hit }
        let kind = classify(extension: ext)
        cache[ext] = kind
        return kind
    }
}
