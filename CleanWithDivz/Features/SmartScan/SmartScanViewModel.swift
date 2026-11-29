import Foundation
import Observation

struct SmartScanReport: Sendable {
    let date: Date
    let duration: TimeInterval
    let filesScanned: Int
    let foldersScanned: Int
    let unreadableItems: Int
    let storage: StorageBreakdown
}

@MainActor
@Observable
final class SmartScanViewModel {
    enum Stage: Int, CaseIterable, Identifiable {
        case junk, storage, applications

        var id: Int { rawValue }

        var title: String {
            switch self {
            case .junk: "System Junk"
            case .storage: "Storage"
            case .applications: "Applications"
            }
        }

        var activity: String {
            switch self {
            case .junk: "Looking for caches, logs and temporary files"
            case .storage: "Measuring folders and finding large files"
            case .applications: "Analyzing installed apps and their data"
            }
        }

        var symbol: String {
            switch self {
            case .junk: SidebarItem.systemJunk.symbol
            case .storage: SidebarItem.storageAnalyzer.symbol
            case .applications: SidebarItem.uninstaller.symbol
            }
        }

        /// Share of the overall progress bar given to each stage.
        var weight: ClosedRange<Double> {
            switch self {
            case .junk: 0...0.25
            case .storage: 0.25...0.80
            case .applications: 0.80...1
            }
        }
    }

    enum Phase: Equatable {
        case idle
        case scanning(Stage)
        case finished
        case failed(String)
    }

    private(set) var phase: Phase = .idle
    private(set) var progress: Double = 0
    private(set) var snapshot = ScanCounter.Snapshot()
    private(set) var report: SmartScanReport?
    private(set) var disk: DiskInfo?
    private(set) var hasFullDiskAccess = true
    private(set) var lastScanDate: Date?
    private(set) var lastScanSummary: String?
    let systemInfo: SystemInfo

    @ObservationIgnored private let context: FeatureContext
    @ObservationIgnored let junk: SystemJunkViewModel
    @ObservationIgnored let largeFiles: LargeFilesViewModel
    @ObservationIgnored let storage: StorageAnalyzerViewModel
    @ObservationIgnored let uninstaller: UninstallerViewModel
    @ObservationIgnored private let counter = ScanCounter()
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var stageBaseBytes: Int64 = 0
    @ObservationIgnored private var appSubStage = 0
    @ObservationIgnored private let defaults: UserDefaults

    init(context: FeatureContext, junk: SystemJunkViewModel, largeFiles: LargeFilesViewModel,
         storage: StorageAnalyzerViewModel, uninstaller: UninstallerViewModel, defaults: UserDefaults = .standard) {
        self.context = context
        self.junk = junk
        self.largeFiles = largeFiles
        self.storage = storage
        self.uninstaller = uninstaller
        self.defaults = defaults
        systemInfo = SystemInfo.current()
        lastScanDate = defaults.object(forKey: "lastSmartScanDate") as? Date
        lastScanSummary = defaults.string(forKey: "lastSmartScanSummary")
        refreshEnvironment()
    }

    var isScanning: Bool { if case .scanning = phase { true } else { false } }

    var currentStage: Stage? { if case .scanning(let stage) = phase { stage } else { nil } }

    func refreshEnvironment() {
        disk = DiskInfo.current()
        hasFullDiskAccess = PermissionService.hasFullDiskAccess(home: context.home)
    }

    func start() {
        guard !isScanning else { return }
        report = nil
        progress = 0
        snapshot = .init()
        counter.reset()
        task = Task { await run() }
    }

    func cancel() { task?.cancel() }

    func showDashboard() {
        guard !isScanning else { return }
        refreshEnvironment()
        phase = .idle
    }

    // MARK: Results (live, so they reflect cleanups done after the scan)

    var junkBytes: Int64 { junk.totalSize }
    var junkSelectedBytes: Int64 { junk.selectedSize }
    var junkCount: Int { junk.items.count }
    var largeFilesList: [LargeFile] { largeFiles.results }
    var largeFilesBytes: Int64 { largeFiles.results.reduce(0) { $0 + $1.size } }
    var appCount: Int { uninstaller.apps.count }
    var appsBytes: Int64 { uninstaller.totalSize }
    var appSupportBytes: Int64 { uninstaller.supportSizes.values.reduce(0, +) }
    var topJunkCategories: [(JunkCategory, Int64)] {
        JunkCategory.allCases.map { ($0, junk.size(of: $0)) }.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }
    }
    var largestApps: [InstalledApp] { Array(uninstaller.apps.sorted { $0.size > $1.size }.prefix(3)) }

    // MARK: Pipeline

    private func run() async {
        let started = Date()
        let counter = counter
        let poller = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        defer { poller.cancel() }

        do {
            refreshEnvironment()
            guard let disk else { throw ScanError.unreadable("/") }

            // A. System junk
            phase = .scanning(.junk)
            let junkScanner = junk.makeScanner()
            let junkItems = try await runDetached { try await junkScanner.scan(counter: counter) }

            // B. Storage analysis + large files (single walk of the home folder)
            stageBaseBytes = counter.snapshot.bytes
            counter.setFraction(0)
            phase = .scanning(.storage)
            let threshold = context.settings.largeFileThresholdBytes
            let storageService = storage.makeAnalysisService(largeFileThreshold: threshold, exclusions: largeFiles.exclusionURLs)
            let storageResult = try await runDetached { try await storageService.analyze(disk: disk, counter: counter) }

            // C. Applications and their support files
            counter.setFraction(0)
            appSubStage = 0
            phase = .scanning(.applications)
            let discovery = uninstaller.makeDiscoveryService()
            let apps = try await runDetached { try await discovery.discover(counter: counter) }
            counter.setFraction(0)
            appSubStage = 1
            let library = uninstaller.libraryURL
            let supportSizes = try await runDetached {
                try await AssociatedFilesFinder.totalSizes(for: apps, library: library, counter: counter)
            }

            let final = counter.snapshot
            junk.load(junkItems)
            largeFiles.load(storageResult.largeFiles, thresholdBytes: threshold)
            storage.load(storageResult.breakdown)
            uninstaller.load(apps, supportSizes: supportSizes)

            report = SmartScanReport(
                date: Date(), duration: Date().timeIntervalSince(started), filesScanned: final.files,
                foldersScanned: final.folders, unreadableItems: final.errors, storage: storageResult.breakdown)
            snapshot = final
            progress = 1
            let summary = "\(junkBytes.formattedBytes) junk · \(storageResult.largeFiles.count) large files · \(apps.count) apps"
            lastScanDate = Date()
            lastScanSummary = summary
            defaults.set(lastScanDate, forKey: "lastSmartScanDate")
            defaults.set(summary, forKey: "lastSmartScanSummary")
            refreshEnvironment()
            phase = .finished
            NotificationService.notify(title: "Smart Scan complete", body: summary, settings: context.settings)
        } catch is CancellationError {
            phase = .idle
            context.toasts.show("Smart Scan stopped.", style: .info)
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    private func tick() {
        let current = counter.snapshot
        snapshot = current
        guard let stage = currentStage else { return }
        let local: Double
        switch stage {
        case .junk:
            local = current.fraction
        case .storage:
            let used = Double(max(disk?.used ?? 1, 1))
            local = min(0.99, Double(current.bytes - stageBaseBytes) / used)
        case .applications:
            local = appSubStage == 0 ? current.fraction * 0.6 : 0.6 + current.fraction * 0.4
        }
        let range = stage.weight
        progress = max(progress, range.lowerBound + (range.upperBound - range.lowerBound) * local)
    }
}
