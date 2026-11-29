import Foundation
import Observation

enum SizeThreshold: String, CaseIterable, Identifiable {
    case mb100, mb500, gb1, gb5, custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .mb100: "100 MB"
        case .mb500: "500 MB"
        case .gb1: "1 GB"
        case .gb5: "5 GB"
        case .custom: "Custom"
        }
    }

    var megabytes: Int? {
        switch self {
        case .mb100: 100
        case .mb500: 500
        case .gb1: 1_000
        case .gb5: 5_000
        case .custom: nil
        }
    }

    static func matching(megabytes: Int) -> SizeThreshold {
        allCases.first { $0.megabytes == megabytes } ?? .custom
    }
}

@MainActor
@Observable
final class LargeFilesViewModel {
    enum Phase: Equatable {
        case idle, scanning, results, failed(String)
    }

    enum SortField: String, CaseIterable, Identifiable {
        case size, name, modified, kind
        var id: String { rawValue }
        var title: String {
            switch self {
            case .size: "Size"
            case .name: "Name"
            case .modified: "Last Modified"
            case .kind: "Type"
            }
        }
    }

    private(set) var phase: Phase = .idle
    private(set) var results: [LargeFile] = []
    /// Threshold that produced `results`; lowering the threshold below it requires a rescan.
    private(set) var scannedThresholdBytes: Int64 = .max
    var selectedIDs: Set<URL> = []
    var searchText = ""
    var kindFilter: FileKind?
    var sortOrder: [KeyPathComparator<LargeFile>] = [KeyPathComparator(\LargeFile.size, order: .reverse)]
    var inspectedID: URL?
    var showInspector = false
    var threshold: SizeThreshold
    var customMegabytes: Int
    private(set) var progress = ScanCounter.Snapshot()
    private(set) var lastScanDate: Date?

    @ObservationIgnored private let context: FeatureContext
    @ObservationIgnored private let counter = ScanCounter()
    @ObservationIgnored private var task: Task<Void, Never>?

    init(context: FeatureContext) {
        self.context = context
        let mb = context.settings.largeFileThresholdMB
        threshold = SizeThreshold.matching(megabytes: mb)
        customMegabytes = mb
    }

    // MARK: Scope

    var roots: [URL] { context.settings.scanLocationURLs }
    var exclusionURLs: [URL] { context.settings.excludedURLs }
    var settings: AppSettings { context.settings }

    var thresholdBytes: Int64 {
        Int64(max(threshold.megabytes ?? customMegabytes, 1)) * 1_000_000
    }

    var needsRescanForThreshold: Bool { phase == .results && thresholdBytes < scannedThresholdBytes }

    func addRoots() {
        context.settings.addScanLocations(FinderActions.chooseFolders(message: "Choose folders to scan for large files"))
    }

    func scanEntireHome() {
        context.settings.largeFileScanLocations = [context.home.path]
    }

    func removeRoot(_ path: String) { context.settings.removeScanLocation(path) }

    func addExclusions() {
        context.settings.addExcludedFolders(FinderActions.chooseFolders(message: "Choose folders to exclude from scanning"))
    }

    func removeExclusion(_ path: String) { context.settings.removeExcludedFolder(path) }

    // MARK: Derived

    var visibleResults: [LargeFile] {
        let minimum = thresholdBytes
        var list = results.filter { $0.size >= minimum }
        if let kindFilter { list = list.filter { $0.kind == kindFilter } }
        let query = searchText.trimmingCharacters(in: .whitespaces)
        if !query.isEmpty {
            list = list.filter { $0.name.localizedCaseInsensitiveContains(query) || $0.url.path.localizedCaseInsensitiveContains(query) }
        }
        return list.sorted(using: sortOrder)
    }

    var visibleSize: Int64 { visibleResults.reduce(0) { $0 + $1.size } }
    var selectedFiles: [LargeFile] { visibleResults.filter { selectedIDs.contains($0.id) } }
    var selectedSize: Int64 { selectedFiles.reduce(0) { $0 + $1.size } }
    var inspectedFile: LargeFile? { inspectedID.flatMap { id in results.first { $0.id == id } } }
    var availableKinds: [FileKind] { FileKind.allCases.filter { kind in results.contains { $0.kind == kind } } }

    var sortField: SortField {
        get {
            switch sortOrder.first?.keyPath {
            case \LargeFile.name: .name
            case \LargeFile.sortDate: .modified
            case \LargeFile.kindTitle: .kind
            default: .size
            }
        }
        set {
            switch newValue {
            case .size: sortOrder = [KeyPathComparator(\LargeFile.size, order: .reverse)]
            case .name: sortOrder = [KeyPathComparator(\LargeFile.name)]
            case .modified: sortOrder = [KeyPathComparator(\LargeFile.sortDate, order: .reverse)]
            case .kind: sortOrder = [KeyPathComparator(\LargeFile.kindTitle)]
            }
        }
    }

    // MARK: Scanning

    func scan() {
        guard phase != .scanning else { return }
        guard !roots.isEmpty else {
            context.toasts.show("Add at least one folder to scan.", style: .info)
            return
        }
        let minimum = thresholdBytes
        let scanner = LargeFileScanner(roots: roots, excluded: exclusionURLs, minimumSize: minimum,
                                       includeHidden: context.settings.includeHiddenFiles)
        let counter = counter
        counter.reset()
        progress = .init()
        phase = .scanning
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
                load(found, thresholdBytes: minimum)
                NotificationService.notify(title: "Large file scan complete",
                                           body: "Found \(found.count) files over \(minimum.formattedBytes).", settings: context.settings)
            } catch is CancellationError {
                phase = results.isEmpty ? .idle : .results
            } catch {
                phase = .failed(error.localizedDescription)
            }
        }
    }

    func cancelScan() { task?.cancel() }

    /// Results never start selected: large files are always an explicit user choice.
    func load(_ files: [LargeFile], thresholdBytes: Int64) {
        results = files
        scannedThresholdBytes = thresholdBytes
        selectedIDs = []
        inspectedID = nil
        lastScanDate = Date()
        phase = .results
    }

    // MARK: Selection & actions

    func setSelected(_ file: LargeFile, _ selected: Bool) {
        if selected { selectedIDs.insert(file.id) } else { selectedIDs.remove(file.id) }
    }

    func selectAllVisible() { selectedIDs.formUnion(visibleResults.map(\.id)) }
    func deselectAll() { selectedIDs.removeAll() }

    func inspect(_ id: URL?) {
        inspectedID = id
        if id != nil { showInspector = true }
    }

    func reveal(_ ids: Set<URL>) { FinderActions.reveal(Array(ids)) }

    func open(_ ids: Set<URL>) { ids.forEach(FinderActions.open) }

    func requestTrash() {
        let targets = selectedFiles
        guard !targets.isEmpty else { return }
        let flow = RemovalFlowModel(
            title: "Move Large Files to Trash",
            message: "Review the files below. They'll be moved to the Trash, where you can still restore them.",
            confirmTitle: "Move to Trash",
            mode: .trash,
            requiresFinalConfirmation: true,
            items: targets.map { .init(id: $0.url, name: $0.name, detail: $0.url.abbreviatedPath, size: $0.size) }
        ) { [weak self] flow in
            guard let self else { return RemovalOutcome(mode: .trash) }
            let outcome = await self.context.performRemoval(
                targets.map { RemovalTarget(url: $0.url, size: $0.size) }, mode: .trash, flow: flow)
            let removed = Set(outcome.removed.map(\.url))
            self.results.removeAll { removed.contains($0.url) }
            self.selectedIDs.subtract(removed)
            self.context.finish(outcome, source: .largeFiles, summary: "Large files (\(outcome.removed.count) files)")
            return outcome
        }
        context.removals.present(flow)
    }
}
