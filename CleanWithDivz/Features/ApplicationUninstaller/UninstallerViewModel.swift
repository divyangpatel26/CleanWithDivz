import AppKit
import Foundation
import Observation

@MainActor
@Observable
final class UninstallerViewModel {
    enum Phase: Equatable {
        case idle, loading, loaded, failed(String)
    }

    enum AppSort: String, CaseIterable, Identifiable {
        case name, size, installDate
        var id: String { rawValue }
        var title: String {
            switch self {
            case .name: "Name"
            case .size: "Size"
            case .installDate: "Install Date"
            }
        }
    }

    enum AppFilter: String, CaseIterable, Identifiable {
        case appStore, otherSources, large, unused
        var id: String { rawValue }
        var title: String {
            switch self {
            case .appStore: "App Store"
            case .otherSources: "Other Sources"
            case .large: "Larger than 1 GB"
            case .unused: "Not Opened in 3 Months"
            }
        }
    }

    enum Layout: String, CaseIterable, Identifiable {
        case grid, list
        var id: String { rawValue }
    }

    private(set) var phase: Phase = .idle
    private(set) var apps: [InstalledApp] = []
    private(set) var supportSizes: [String: Int64] = [:]
    private(set) var progress = ScanCounter.Snapshot()
    var search = ""
    var sort: AppSort = .name
    var filter: AppFilter?
    var layout: Layout = .grid
    private(set) var selectedAppID: String?
    private(set) var associated: [AssociatedFile] = []
    private(set) var isLoadingAssociated = false
    var selectedAssociated: Set<URL> = []
    var pendingQuit: InstalledApp?

    @ObservationIgnored private let context: FeatureContext
    @ObservationIgnored private let counter = ScanCounter()
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var associatedTask: Task<Void, Never>?

    init(context: FeatureContext) {
        self.context = context
    }

    var libraryURL: URL { context.home.appendingPathComponent("Library", isDirectory: true) }

    func makeDiscoveryService() -> AppDiscoveryService {
        AppDiscoveryService(searchRoots: AppDiscoveryService.defaultRoots(home: context.home),
                            excludedBundleIDs: Set([Bundle.main.bundleIdentifier].compactMap { $0 }))
    }

    // MARK: Derived

    var visibleApps: [InstalledApp] {
        var list = apps
        let query = search.trimmingCharacters(in: .whitespaces)
        if !query.isEmpty {
            list = list.filter {
                $0.name.localizedCaseInsensitiveContains(query)
                    || ($0.developer?.localizedCaseInsensitiveContains(query) ?? false)
                    || ($0.bundleID?.localizedCaseInsensitiveContains(query) ?? false)
            }
        }
        switch filter {
        case .appStore: list = list.filter(\.isAppStore)
        case .otherSources: list = list.filter { !$0.isAppStore }
        case .large: list = list.filter { $0.size >= 1_000_000_000 }
        case .unused:
            let cutoff = Date().addingTimeInterval(-90 * 86_400)
            list = list.filter { ($0.lastOpened ?? .distantPast) < cutoff }
        case nil: break
        }
        switch sort {
        case .name: list.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .size: list.sort { $0.size > $1.size }
        case .installDate: list.sort { $0.sortInstallDate > $1.sortInstallDate }
        }
        return list
    }

    var totalSize: Int64 { apps.reduce(0) { $0 + $1.size } }
    var selectedApp: InstalledApp? { selectedAppID.flatMap { id in apps.first { $0.id == id } } }
    var selectedAssociatedSize: Int64 {
        associated.filter { selectedAssociated.contains($0.url) }.reduce(0) { $0 + $1.size }
    }

    func isRunning(_ app: InstalledApp) -> Bool { !runningInstances(of: app).isEmpty }

    private func runningInstances(of app: InstalledApp) -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter {
            $0.bundleURL?.standardizedFileURL == app.url.standardizedFileURL
                || (app.bundleID != nil && $0.bundleIdentifier == app.bundleID)
        }
    }

    // MARK: Discovery

    func discoverIfNeeded() {
        if phase == .idle { discover() }
    }

    func discover() {
        guard phase != .loading else { return }
        phase = .loading
        counter.reset()
        let service = makeDiscoveryService()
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
                let found = try await runDetached { try await service.discover(counter: counter) }
                load(found, supportSizes: supportSizes)
            } catch is CancellationError {
                phase = apps.isEmpty ? .idle : .loaded
            } catch {
                phase = .failed(error.localizedDescription)
            }
        }
    }

    func cancelDiscovery() { task?.cancel() }

    func load(_ found: [InstalledApp], supportSizes: [String: Int64]) {
        apps = found
        self.supportSizes = supportSizes
        if let id = selectedAppID, !found.contains(where: { $0.id == id }) { select(nil) }
        phase = .loaded
    }

    // MARK: Selection

    func select(_ app: InstalledApp?) {
        selectedAppID = app?.id
        associated = []
        selectedAssociated = []
        associatedTask?.cancel()
        guard let app else { return }
        isLoadingAssociated = true
        let finder = AssociatedFilesFinder(library: libraryURL, installedApps: apps)
        associatedTask = Task {
            let files = (try? await runDetached { finder.find(for: app) }) ?? []
            guard !Task.isCancelled, selectedAppID == app.id else { return }
            associated = files
            selectedAssociated = Set(files.filter { !$0.isShared }.map(\.url))
            supportSizes[app.id] = files.filter { !$0.isShared }.reduce(0) { $0 + $1.size }
            isLoadingAssociated = false
        }
    }

    func setAssociated(_ file: AssociatedFile, selected: Bool) {
        if selected { selectedAssociated.insert(file.url) } else { selectedAssociated.remove(file.url) }
    }

    func reveal(_ app: InstalledApp) { FinderActions.reveal([app.url]) }

    // MARK: Uninstall

    func requestUninstall(_ app: InstalledApp) {
        guard !app.isSystemProtected else {
            context.toasts.show("\(app.name) is part of macOS and protected by System Integrity Protection.", style: .warning)
            return
        }
        guard !isLoadingAssociated, selectedAppID == app.id else { return }
        if isRunning(app) {
            pendingQuit = app
        } else {
            presentUninstallFlow(app)
        }
    }

    /// Asks the app to quit normally (never force-quits), then continues to the review sheet.
    func quitAndContinue(_ app: InstalledApp) {
        pendingQuit = nil
        let instances = runningInstances(of: app)
        instances.forEach { $0.terminate() }
        Task {
            for _ in 0..<40 where !instances.allSatisfy(\.isTerminated) {
                try? await Task.sleep(for: .milliseconds(200))
            }
            if instances.allSatisfy(\.isTerminated) {
                presentUninstallFlow(app)
            } else {
                context.toasts.show("\(app.name) didn't quit. Save your work, quit it, then try again.", style: .warning)
            }
        }
    }

    private func presentUninstallFlow(_ app: InstalledApp) {
        let files = associated.filter { selectedAssociated.contains($0.url) }
        var items: [RemovalFlowModel.Item] = [
            .init(id: app.url, name: app.name + ".app", detail: app.url.abbreviatedPath, size: app.size,
                  badge: app.requiresAdmin ? "Needs admin" : nil),
        ]
        items += files.map { .init(id: $0.url, name: $0.url.lastPathComponent, detail: "\($0.kind.title) · \($0.url.parentDisplayPath)", size: $0.size) }
        let message = app.requiresAdmin
            ? "\(app.name) is owned by an administrator. macOS will ask for an administrator password before moving it to the Trash. The items below will be moved to the Trash."
            : "The application and the selected related files will be moved to the Trash. Deselect anything you want to keep before continuing."
        let flow = RemovalFlowModel(
            title: "Uninstall \(app.name)", message: message, confirmTitle: "Uninstall",
            mode: .trash, requiresFinalConfirmation: true, items: items
        ) { [weak self] flow in
            guard let self else { return RemovalOutcome(mode: .trash) }
            return await self.performUninstall(app, files: files, flow: flow)
        }
        context.removals.present(flow)
    }

    private func performUninstall(_ app: InstalledApp, files: [AssociatedFile], flow: RemovalFlowModel) async -> RemovalOutcome {
        let targets = [RemovalTarget(url: app.url, size: app.size)] + files.map { RemovalTarget(url: $0.url, size: $0.size) }
        var outcome = await context.performRemoval(targets, mode: .trash, flow: flow)

        // Admin-owned bundles: hand off to NSWorkspace, which asks macOS for authorization like Finder does.
        if let index = outcome.failed.firstIndex(where: { $0.url == app.url && $0.isPermissionError }) {
            do {
                let moved = try await NSWorkspace.shared.recycle([app.url])
                outcome.failed.remove(at: index)
                outcome.removed.insert(RemovedItem(url: app.url, trashURL: moved[app.url], size: app.size), at: 0)
            } catch {
                outcome.failed[index].reason = "Administrator authorization was cancelled or denied."
            }
        }

        if outcome.removed.contains(where: { $0.url == app.url }) {
            apps.removeAll { $0.id == app.id }
            supportSizes[app.id] = nil
            select(nil)
        } else {
            let removed = Set(outcome.removed.map(\.url))
            associated.removeAll { removed.contains($0.url) }
            selectedAssociated.subtract(removed)
        }
        context.finish(outcome, source: .uninstaller, summary: "Uninstalled \(app.name)")
        return outcome
    }
}
