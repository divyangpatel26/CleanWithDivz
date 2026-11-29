import AppKit
import Foundation
import Observation

/// Live system readings for the menu bar dashboard. Monitoring only runs while the dashboard is visible.
@MainActor
@Observable
final class MenuBarViewModel {
    private(set) var disk: DiskInfo?
    private(set) var memory: MemoryReading?
    private(set) var cpu: CPUReading?
    private(set) var battery: BatteryReading?
    private(set) var batteryChecked = false
    private(set) var wifi: WiFiStatus?
    private(set) var throughput: NetworkThroughput?
    private(set) var bluetooth: BluetoothSnapshot?
    private(set) var security: SecurityStatus?
    private(set) var health: MacHealthStatus = .good
    private(set) var healthReasons: [String] = []
    private(set) var hasHealth = false
    private(set) var speedTest: SpeedTestPhase = .idle
    private(set) var topApps: [AppMemoryUsage] = []
    private(set) var isMonitoring = false
    var showMemoryPanel = false {
        didSet { if showMemoryPanel { refreshTopApps() } }
    }

    let modelName: String
    let modelSymbol: String
    let connectivity = ConnectivityMonitor()

    @ObservationIgnored private let cpuMonitor = CPUMonitor()
    @ObservationIgnored private let networkMonitor = NetworkThroughputMonitor()
    @ObservationIgnored private var monitorTask: Task<Void, Never>?
    @ObservationIgnored private var speedTask: Task<Void, Never>?
    @ObservationIgnored private var tick = 0
    @ObservationIgnored private var bluetoothInFlight = false

    static let interval: Duration = .seconds(2)

    init(systemInfo: SystemInfo) {
        let name = MacModel.marketingName() ?? MacModel.family(fromIdentifier: systemInfo.modelIdentifier)
        modelName = name
        modelSymbol = MacModel.symbol(for: name)
    }

    // MARK: Lifecycle

    func start() {
        guard monitorTask == nil else { return }
        isMonitoring = true
        connectivity.start()
        networkMonitor.reset()
        tick = 0
        let cpuMonitor = cpuMonitor, networkMonitor = networkMonitor
        // Prime the delta-based samplers so the first visible refresh already has rates.
        _ = cpuMonitor.sample()
        _ = networkMonitor.sample()
        monitorTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(for: Self.interval)
            }
        }
    }

    func stop() {
        monitorTask?.cancel()
        monitorTask = nil
        connectivity.stop()
        isMonitoring = false
        showMemoryPanel = false
    }

    private func refresh() async {
        let cpuMonitor = cpuMonitor, networkMonitor = networkMonitor
        let readings = await Task.detached(priority: .utility) {
            (cpuMonitor.sample(), MemoryMonitor.read(), networkMonitor.sample(), BatteryMonitor.read())
        }.value
        cpu = readings.0
        memory = readings.1 ?? memory
        throughput = readings.2 ?? throughput
        battery = readings.3
        batteryChecked = true
        wifi = connectivity.wifiStatus()

        let currentTick = tick
        tick += 1
        if currentTick % 5 == 0 { disk = DiskInfo.current() }
        if showMemoryPanel, currentTick % 2 == 0 { refreshTopApps() }
        evaluateHealth()

        if security == nil || currentTick % 300 == 0 {
            security = await Task.detached(priority: .utility) { SecurityMonitor.read() }.value
            evaluateHealth()
        }
        // IOBluetooth can be slow (and the first call may show the Bluetooth permission prompt), so it runs
        // off the main thread and never overlaps with itself.
        if currentTick % 5 == 0, !bluetoothInFlight {
            bluetoothInFlight = true
            let snapshot = await Task.detached(priority: .utility) { BluetoothMonitor.read() }.value
            bluetooth = snapshot
            bluetoothInFlight = false
        }
    }

    private func evaluateHealth() {
        let freeFraction = disk.map { $0.total > 0 ? Double($0.available) / Double($0.total) : 1 }
        let result = MacHealthEvaluator.evaluate(MacHealthInputs(
            diskFreeFraction: freeFraction,
            memoryPressure: memory?.pressureLevel,
            thermalState: cpu?.thermalState ?? ProcessInfo.processInfo.thermalState,
            batteryCondition: battery?.condition,
            security: security))
        health = result.status
        healthReasons = result.reasons
        hasHealth = disk != nil && memory != nil
    }

    // MARK: Memory

    func refreshTopApps() {
        let own = ProcessInfo.processInfo.processIdentifier
        let apps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != own && !$0.isTerminated }
            .map { ($0.processIdentifier, $0.localizedName ?? "App", $0.bundleURL) }
        Task {
            let usages = await Task.detached(priority: .utility) {
                apps.compactMap { pid, name, url in
                    MemoryMonitor.footprint(of: pid).map { AppMemoryUsage(pid: pid, name: name, bundleURL: url, footprint: $0) }
                }
                .sorted { $0.footprint > $1.footprint }
            }.value
            topApps = Array(usages.prefix(6))
        }
    }

    /// Asks an app to quit normally, exactly like choosing Quit from its menu (it may ask to save).
    func quit(_ usage: AppMemoryUsage) {
        NSRunningApplication(processIdentifier: usage.pid)?.terminate()
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            refreshTopApps()
        }
    }

    func openActivityMonitor() {
        let url = URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: Speed test

    func startSpeedTest() {
        guard !speedTest.isRunning else { return }
        speedTest = .latency
        let service = SpeedTestService()
        speedTask = Task {
            do {
                let result = try await runDetached {
                    try await service.run { phase in
                        Task { @MainActor in self.applySpeedTestProgress(phase) }
                    }
                }
                speedTest = .finished(result)
            } catch is CancellationError {
                speedTest = .idle
            } catch {
                speedTest = .failed(SpeedTestService.describe(error))
            }
        }
    }

    func cancelSpeedTest() {
        speedTask?.cancel()
        speedTask = nil
        speedTest = .idle
    }

    func dismissSpeedTestResult() {
        if !speedTest.isRunning { speedTest = .idle }
    }

    /// Progress callbacks may arrive after completion; never let them overwrite a final state.
    private func applySpeedTestProgress(_ phase: SpeedTestPhase) {
        guard speedTest.isRunning else { return }
        speedTest = phase
    }
}
