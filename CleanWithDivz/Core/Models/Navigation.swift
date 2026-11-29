import SwiftUI

enum SidebarSection: String, CaseIterable, Identifiable {
    case smartCare = "Smart Care"
    case cleanup = "Cleanup"
    case storage = "Storage"
    case applications = "Applications"

    var id: String { rawValue }
    var items: [SidebarItem] { SidebarItem.allCases.filter { $0.section == self } }
}

enum SidebarItem: String, CaseIterable, Identifiable, Hashable {
    case smartScan
    case systemJunk
    case storageAnalyzer
    case largeFiles
    case uninstaller

    var id: String { rawValue }

    var title: String {
        switch self {
        case .smartScan: "Smart Scan"
        case .systemJunk: "System Junk"
        case .storageAnalyzer: "Storage Analyzer"
        case .largeFiles: "Large Files"
        case .uninstaller: "Uninstaller"
        }
    }

    var subtitle: String {
        switch self {
        case .smartScan: "One scan for junk, storage and apps"
        case .systemJunk: "Caches, logs and temporary files"
        case .storageAnalyzer: "See what takes up your disk"
        case .largeFiles: "Find files that eat space"
        case .uninstaller: "Remove apps and their leftovers"
        }
    }

    var symbol: String {
        switch self {
        case .smartScan: "sparkles"
        case .systemJunk: "bubbles.and.sparkles.fill"
        case .storageAnalyzer: "chart.pie.fill"
        case .largeFiles: "doc.text.magnifyingglass"
        case .uninstaller: "xmark.bin.fill"
        }
    }

    var section: SidebarSection {
        switch self {
        case .smartScan: .smartCare
        case .systemJunk: .cleanup
        case .storageAnalyzer, .largeFiles: .storage
        case .uninstaller: .applications
        }
    }

    var colors: [Color] {
        switch self {
        case .smartScan: [Theme.cyan, Theme.blue, Theme.purple]
        case .systemJunk: [Theme.teal, Theme.cyan]
        case .storageAnalyzer: [Theme.cyan, Theme.blue]
        case .largeFiles: [Theme.blue, Theme.indigo]
        case .uninstaller: [Theme.indigo, Theme.purple]
        }
    }

    var tint: Color { colors.last ?? Theme.blue }

    var shortcut: KeyEquivalent {
        switch self {
        case .smartScan: "1"
        case .systemJunk: "2"
        case .storageAnalyzer: "3"
        case .largeFiles: "4"
        case .uninstaller: "5"
        }
    }
}
