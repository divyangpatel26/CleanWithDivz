import AppKit
import Foundation
import Observation

@MainActor
@Observable
final class SystemJunkViewModel {
    enum Phase: Equatable {
        case idle, scanning, results, failed(String)
    }

    enum SortField: String, CaseIterable, Identifiable {
        case size, name, modified
        var id: String { rawValue }
        var title: String {
            switch self {
            case .size: "Size"
            case .name: "Name"
            case .modified: "Last Modified"
            }
        }
    }

    private(set) var phase: Phase = .idle
    private(set) var items: [JunkItem] = []
    var selectedIDs: Set<URL> = []
    var searchText = ""
    var categoryFilter: JunkCategory?
    var sortOrder: [KeyPathComparator<JunkItem>] = [KeyPathComparator(\JunkItem.size, order: .reverse)]
    var inspectedID: URL?
    var showInspector = false
    private(set) var progress = ScanCounter.Snapshot()
    private(set) var lastScanDate: Date?

    @ObservationIgnored private let context: FeatureContext
    @ObservationIgnored private let counter = ScanCounter()
    @ObservationIgnored private var task: Task<Void, Never>?

    init(context: FeatureContext) {
        self.context = context
    }

    // MARK: Derived data

    var visibleItems: [JunkItem] {
        var list = items
        if let categoryFilter { list = list.filter { $0.category == categoryFilter } }
        let query = searchText.trimmingCharacters(in: .whitespaces)
        if !query.isEmpty {
            list = list.filter { $0.name.localizedCaseInsensitiveContains(query) || $0.url.path.localizedCaseInsensitiveContains(query) }
        }
        return list.sorted(using: sortOrder)
    }

    var totalSize: Int64 { items.reduce(0) { $0 + $1.size } }
    var selectedItems: [JunkItem] { items.filter { selectedIDs.contains($0.id) } }
    var selectedSize: Int64 { selectedItems.reduce(0) { $0 + $1.size } }
    var inspectedItem: JunkItem? { inspectedID.flatMap { id in items.first { $0.id == id } } }

    var sortField: SortField {
        get {
            switch sortOrder.first?.keyPath {
            case \JunkItem.name: .name
            case \JunkItem.sortDate: .modified
            default: .size
            }
        }
        set {
            switch newValue {
            case .size: sortOrder = [KeyPathComparator(\JunkItem.size, order: .reverse)]
            case .name: sortOrder = [KeyPathComparator(\JunkItem.name)]
            case .modified: sortOrder = [KeyPathComparator(\JunkItem.sortDate, order: .reverse)]
            }
        }
    }

    func size(of category: JunkCategory) -> Int64 {
        items.lazy.filter { $0.category == category }.reduce(0) { $0 + $1.size }
    }

    func count(of category: JunkCategory) -> Int { items.lazy.filter { $0.category == category }.count }

    func selectedCount(of category: JunkCategory) -> Int {
        items.lazy.filter { $0.category == category && self.selectedIDs.contains($0.id) }.count
    }

    // MARK: Scanning

    func makeScanner() -> JunkScanner {
        var scanner = JunkScanner(locations: JunkScanner.defaultLocations(
            home: context.home,
            temporaryDirectory: URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true),
            diagnosticAgeDays: context.settings.diagnosticReportAgeDays,
            tempAgeDays: context.settings.tempFileAgeDays))
        if let own = Bundle.main.bundleIdentifier { scanner.protectedNames.insert(own) }
        scanner.runningBundleIDs = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        return scanner
    }

    func scan() {
        guard phase != .scanning else { return }
        phase = .scanning
        counter.reset()
        progress = .init()
        let scanner = makeScanner()
        let counter = counter
        task = Task {
            let poller = Task {
                while !Task.isCancelled {
                    self.progress = counter.snapshot
                    try? await Task.sleep(for: .milliseconds(120))
                }
            }
            defer { poller.cancel() }
            do {
                let found = try await runDetached { try await scanner.scan(counter: counter) }
                load(found)
                NotificationService.notify(title: "Junk scan complete",
                                           body: "Found \(totalSize.formattedBytes) of junk.", settings: context.settings)
            } catch is CancellationError {
                phase = items.isEmpty ? .idle : .results
            } catch {
                phase = .failed(error.localizedDescription)
            }
        }
    }

    func cancelScan() { task?.cancel() }

    /// Loads results from this module or from Smart Scan.
    func load(_ found: [JunkItem]) {
        items = found
        let skipInUse = context.settings.skipRunningAppCaches
        selectedIDs = Set(found.filter { !(skipInUse && $0.isInUse) }.map(\.id))
        lastScanDate = Date()
        inspectedID = nil
        phase = .results
    }

    // MARK: Selection

    func setSelected(_ item: JunkItem, _ selected: Bool) {
        if selected { selectedIDs.insert(item.id) } else { selectedIDs.remove(item.id) }
    }

    func selectAllVisible() { selectedIDs.formUnion(visibleItems.map(\.id)) }
    func deselectAllVisible() { selectedIDs.subtract(visibleItems.map(\.id)) }

    func setCategory(_ category: JunkCategory, selected: Bool) {
        let ids = items.filter { $0.category == category }.map(\.id)
        if selected { selectedIDs.formUnion(ids) } else { selectedIDs.subtract(ids) }
    }

    func inspect(_ id: URL?) {
        inspectedID = id
        if id != nil { showInspector = true }
    }

    // MARK: Cleaning

    func requestClean(source: CleanupSource = .systemJunk) {
        let targets = selectedItems
        guard !targets.isEmpty else {
            context.toasts.show("Select some items to clean first.", style: .info)
            return
        }
        let mode: RemovalMode = context.settings.moveToTrash ? .trash : .permanent
        let flow = RemovalFlowModel(
            title: "Clean System Junk",
            message: mode == .trash
                ? "These items will be moved to the Trash. Apps recreate caches and logs as needed."
                : "These items will be deleted permanently. Turn on “Move files to Trash” in Settings to keep a safety net.",
            confirmTitle: mode == .trash ? "Move to Trash" : "Delete Permanently",
            mode: mode,
            requiresFinalConfirmation: context.settings.confirmBeforeCleaning,
            items: targets.map {
                .init(id: $0.url, name: $0.name, detail: $0.url.abbreviatedPath, size: $0.size,
                      badge: $0.isInUse ? "App running" : nil)
            }
        ) { [weak self] flow in
            guard let self else { return RemovalOutcome(mode: mode) }
            return await self.performClean(targets, mode: mode, flow: flow, source: source)
        }
        context.removals.present(flow)
    }

    private func performClean(_ targets: [JunkItem], mode: RemovalMode, flow: RemovalFlowModel,
                              source: CleanupSource) async -> RemovalOutcome {
        let outcome = await context.performRemoval(
            targets.map { RemovalTarget(url: $0.url, size: $0.size) }, mode: mode, flow: flow)
        let removed = Set(outcome.removed.map(\.url))
        items.removeAll { removed.contains($0.url) }
        selectedIDs.subtract(removed)
        context.finish(outcome, source: source, summary: "System junk (\(outcome.removed.count) items)")
        return outcome
    }
}
