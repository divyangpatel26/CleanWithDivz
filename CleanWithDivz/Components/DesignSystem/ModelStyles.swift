import SwiftUI

extension FileKind {
    var color: Color {
        switch self {
        case .video: Theme.purple
        case .audio: Color(red: 0.93, green: 0.40, blue: 0.62)
        case .image: Theme.cyan
        case .document: Theme.blue
        case .archive: Color(red: 0.96, green: 0.66, blue: 0.25)
        case .diskImage: Theme.indigo
        case .application: Theme.teal
        case .code: Color(red: 0.42, green: 0.72, blue: 0.36)
        case .other: Color(nsColor: .systemGray)
        }
    }
}

extension StorageCategory {
    var color: Color {
        switch self {
        case .applications: Theme.teal
        case .documents: Theme.blue
        case .photos: Theme.cyan
        case .videos: Theme.purple
        case .audio: Color(red: 0.93, green: 0.40, blue: 0.62)
        case .other: Theme.indigo.opacity(0.75)
        case .systemData: Color(nsColor: .systemGray)
        }
    }
}

extension JunkCategory {
    var colors: [Color] {
        switch self {
        case .appCaches: [Theme.cyan, Theme.blue]
        case .browserCaches: [Theme.blue, Theme.indigo]
        case .tempFiles: [Theme.teal, Theme.cyan]
        case .userLogs: [Theme.indigo, Theme.purple]
        case .diagnosticReports: [Theme.purple, Color(red: 0.80, green: 0.36, blue: 0.85)]
        case .developerJunk: [Theme.blue, Theme.purple]
        }
    }
}

extension ToastCenter.Style {
    var color: Color {
        switch self {
        case .success: Theme.success
        case .info: Theme.blue
        case .warning: Theme.warning
        case .error: Theme.danger
        }
    }

    var symbol: String {
        switch self {
        case .success: "checkmark.circle.fill"
        case .info: "info.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .error: "xmark.octagon.fill"
        }
    }
}
