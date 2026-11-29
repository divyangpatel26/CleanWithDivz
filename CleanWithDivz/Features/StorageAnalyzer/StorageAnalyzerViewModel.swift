import Foundation
import Observation

@MainActor
@Observable
final class StorageAnalyzerViewModel {
    enum LensSort: String, CaseIterable, Identifiable {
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

    private(set) var disk: DiskInfo?
    private(set) var breakdown: StorageBreakdown?
    private(set) var isAnalyzing = false
    private(set) var analysisProgress = ScanCounter.Snapshot()
    private(set) var analysisError: String?

    // Space Lens
    private(set) var pathStack: [URL]
    private(set) var levels: [URL: FolderLevel] = [:]
    private(set) var isLoadingLevel = false
    private(set) var levelProgress = ScanCounter.Snapshot()
    private(set) var levelError: String?
    var lensSearch = ""
    var lensKind: FileKind?
    var lensSort: LensSort = .size
    var selectedNodeID: URL?
    var hoveredCategory: String?

    @ObservationIgnored private let context: FeatureContext
    @ObservationIgnored private let analysisCounter = ScanCounter()
    @ObservationIgnored private let levelCounter = ScanCounter()
    @ObservationIgnored private var analysisTask: Task<Void, Never>?
    @ObservationIgnored private var levelTask: Task<Void, Never>?
    @ObservationIgnored private var levelGeneration = 0

    init(context: FeatureContext) {
        self.context = context
        pathStack = [context.home]
        disk = DiskInfo.current()
    }

    // MARK: Overview

    func makeAnalysisService(largeFileThreshold: Int64?, exclusions: [URL]) -> StorageAnalysisService {
        StorageAnalysisService(
            home: context.home,
            applicationRoots: AppDiscoveryService.defaultRoots(home: context.home),
            largeFileThreshold: largeFileThreshold,
            largeFileExclusions: exclusions)
    }

    func analyzeCategories() {
        guard !isAnalyzing else { return }
        disk = DiskInfo.current()
        guard let disk else {
            analysisError = "Couldn't read the startup disk's capacity."
            return
        }
        isAnalyzing = true
        analysisError = nil
        let service = makeAnalysisService(largeFileThreshold: nil, exclusions: [])
        let counter = analysisCounter
        counter.reset()
        analysisTask = Task {
            let poller = Task {
                while !Task.isCancelled {
                    self.analysisProgress = counter.snapshot
                    try? await Task.sleep(for: .milliseconds(150))
                }
            }
            defer { poller.cancel() }
            do {
                let result = try await runDetached { try await service.analyze(disk: disk, counter: counter) }
                load(result.breakdown)
            } catch is CancellationError {
                // Keep any previous breakdown.
            } catch {
                analysisError = error.localizedDescription
            }
            isAnalyzing = false
        }
    }

    func cancelAnalysis() { analysisTask?.cancel() }

    func load(_ breakdown: StorageBreakdown) {
        self.breakdown = breakdown
        disk = breakdown.disk
    }

    var analysisFraction: Double {
        guard let disk, disk.used > 0 else { return 0 }
        return min(0.99, Double(analysisProgress.bytes) / Double(disk.used))
    }

    // MARK: Space Lens

    var currentURL: URL { pathStack.last ?? context.home }
    var currentLevel: FolderLevel? { levels[currentURL] }
    var canGoBack: Bool { pathStack.count > 1 }

    var visibleNodes: [FolderNode] {
        guard let level = currentLevel else { return [] }
        var nodes = level.children
        if let lensKind { nodes = nodes.filter { $0.dominantKind == lensKind } }
        let query = lensSearch.trimmingCharacters(in: .whitespaces)
        if !query.isEmpty { nodes = nodes.filter { $0.name.localizedCaseInsensitiveContains(query) } }
        switch lensSort {
        case .size: nodes.sort { $0.size > $1.size }
        case .name: nodes.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .modified: nodes.sort { $0.sortDate > $1.sortDate }
        }
        return nodes
    }

    /// Largest tiles for the treemap (tiny items would be invisible anyway).
    var treemapNodes: [FolderNode] {
        Array(visibleNodes.filter { $0.size > 0 }.sorted { $0.size > $1.size }.prefix(80))
    }

    var selectedNode: FolderNode? {
        selectedNodeID.flatMap { id in currentLevel?.children.first { $0.id == id } }
    }

    func startLensIfNeeded() {
        if levels[currentURL] == nil, !isLoadingLevel { loadLevel(currentURL) }
    }

    func chooseFolder() {
        guard let url = FinderActions.chooseFolders(message: "Choose a folder or disk to analyze", multiple: false,
                                                    startingAt: currentURL).first else { return }
        pathStack = [url]
        selectedNodeID = nil
        loadLevel(url)
    }

    func open(_ node: FolderNode) {
        guard node.isDirectory, !node.isSymlink else {
            selectedNodeID = node.id
            return
        }
        pathStack.append(node.url)
        selectedNodeID = nil
        lensSearch = ""
        if levels[node.url] == nil { loadLevel(node.url) }
    }

    func goBack() {
        guard canGoBack else { return }
        pathStack.removeLast()
        selectedNodeID = nil
        if levels[currentURL] == nil { loadLevel(currentURL) }
    }

    func jump(to index: Int) {
        guard pathStack.indices.contains(index), index < pathStack.count - 1 else { return }
        pathStack.removeLast(pathStack.count - index - 1)
        selectedNodeID = nil
        if levels[currentURL] == nil { loadLevel(currentURL) }
    }

    /// Re-measures the current folder; cached levels are discarded since sizes may have changed.
    func refresh() {
        levels.removeAll()
        disk = DiskInfo.current()
        loadLevel(currentURL)
    }

    func revealCurrent() {
        FinderActions.reveal([selectedNode?.url ?? currentURL])
    }

    private func loadLevel(_ url: URL) {
        levelTask?.cancel()
        levelGeneration += 1
        let generation = levelGeneration
        isLoadingLevel = true
        levelError = nil
        let counter = levelCounter
        counter.reset()
        let analyzer = FolderAnalyzer()
        levelTask = Task {
            let poller = Task {
                while !Task.isCancelled {
                    self.levelProgress = counter.snapshot
                    try? await Task.sleep(for: .milliseconds(120))
                }
            }
            defer { poller.cancel() }
            do {
                let level = try await runDetached { try await analyzer.analyze(url, counter: counter) }
                levels[url] = level
            } catch is CancellationError {
                // Superseded by another navigation.
            } catch {
                if generation == levelGeneration { levelError = error.localizedDescription }
            }
            if generation == levelGeneration { isLoadingLevel = false }
        }
    }
}
