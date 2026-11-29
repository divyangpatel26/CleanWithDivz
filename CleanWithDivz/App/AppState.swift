import AppKit
import Observation
import SwiftUI

/// Shared dependencies injected into every feature view model.
@MainActor
struct FeatureContext {
    let settings: AppSettings
    let history: CleanupHistoryStore
    let toasts: ToastCenter
    let removals: RemovalCoordinator
    let remover: FileRemovalService
    let home: URL

    /// Records a finished removal, refreshes the user and returns the outcome unchanged.
    func finish(_ outcome: RemovalOutcome, source: CleanupSource, summary: String) {
        history.record(outcome, source: source, summary: summary)
        let size = outcome.bytesRecovered.formattedBytes
        if outcome.failed.isEmpty {
            toasts.show(outcome.mode == .trash ? "Moved \(size) to the Trash" : "Removed \(size)", style: .success)
        } else if outcome.removed.isEmpty {
            toasts.show("Couldn't remove \(outcome.failed.count) item(s)", style: .error)
        } else {
            toasts.show("Removed \(size). \(outcome.failed.count) item(s) couldn't be removed.", style: .warning)
        }
        NotificationService.notify(title: "Cleanup complete", body: "\(summary): \(size) recovered.", settings: settings)
    }

    /// Runs a removal off the main thread, forwarding progress to the flow sheet.
    func performRemoval(_ targets: [RemovalTarget], mode: RemovalMode, flow: RemovalFlowModel) async -> RemovalOutcome {
        let service = remover
        return await Task.detached(priority: .userInitiated) {
            service.remove(targets, mode: mode) { completed in
                Task { @MainActor in flow.updateProgress(completed) }
            }
        }.value
    }
}

@MainActor
@Observable
final class AppState {
    var selection: SidebarItem = .smartScan

    let settings: AppSettings
    let history: CleanupHistoryStore
    let toasts: ToastCenter
    let removals: RemovalCoordinator
    let junk: SystemJunkViewModel
    let largeFiles: LargeFilesViewModel
    let storage: StorageAnalyzerViewModel
    let uninstaller: UninstallerViewModel
    let smartScan: SmartScanViewModel
    let menuBar: MenuBarViewModel

    init(settings: AppSettings? = nil, history: CleanupHistoryStore? = nil) {
        let settings = settings ?? AppSettings()
        let history = history ?? CleanupHistoryStore()
        let toasts = ToastCenter()
        let removals = RemovalCoordinator()
        let home = FileManager.default.homeDirectoryForCurrentUser
        let remover = FileRemovalService(backend: SystemTrashBackend(), safety: SafetyGuard(home: home))
        let context = FeatureContext(settings: settings, history: history, toasts: toasts,
                                     removals: removals, remover: remover, home: home)
        self.settings = settings
        self.history = history
        self.toasts = toasts
        self.removals = removals
        junk = SystemJunkViewModel(context: context)
        largeFiles = LargeFilesViewModel(context: context)
        storage = StorageAnalyzerViewModel(context: context)
        uninstaller = UninstallerViewModel(context: context)
        smartScan = SmartScanViewModel(context: context, junk: junk, largeFiles: largeFiles,
                                       storage: storage, uninstaller: uninstaller)
        menuBar = MenuBarViewModel(systemInfo: smartScan.systemInfo)
    }

    func select(_ item: SidebarItem) {
        withAnimation(.easeInOut(duration: 0.2)) { selection = item }
    }

    /// Small badge shown next to sidebar items once results exist.
    func badge(for item: SidebarItem) -> String? {
        switch item {
        case .smartScan: return nil
        case .systemJunk: return junk.items.isEmpty ? nil : junk.totalSize.formattedBytes
        case .storageAnalyzer: return nil
        case .largeFiles: return largeFiles.results.isEmpty ? nil : largeFiles.results.count.formattedCount
        case .uninstaller: return uninstaller.apps.isEmpty ? nil : uninstaller.apps.count.formattedCount
        }
    }
}
