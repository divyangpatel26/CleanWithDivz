import AppKit
import SwiftUI
import XCTest
@testable import CleanWithDivz

final class SystemMonitorTests: XCTestCase {
    func testCPUUsageIsDeltaBasedAndBounded() async throws {
        let monitor = CPUMonitor()
        XCTAssertNil(monitor.sample().usage, "First sample has no baseline")
        try await Task.sleep(for: .milliseconds(300))
        let reading = monitor.sample()
        let usage = try XCTUnwrap(reading.usage)
        XCTAssertGreaterThanOrEqual(usage, 0)
        XCTAssertLessThanOrEqual(usage, 1)
        XCTAssertGreaterThan(reading.coreCount, 0)
    }

    func testMemoryReadingIsConsistent() throws {
        let memory = try XCTUnwrap(MemoryMonitor.read())
        XCTAssertEqual(memory.total, ProcessInfo.processInfo.physicalMemory)
        XCTAssertGreaterThan(memory.used, 0)
        XCTAssertLessThanOrEqual(memory.used, memory.total)
        XCTAssertEqual(memory.used + memory.available, memory.total)
        if let pressure = memory.pressurePercent { XCTAssertTrue((0...100).contains(pressure)) }
        XCTAssertNotNil(MemoryMonitor.footprint(of: ProcessInfo.processInfo.processIdentifier))
    }

    func testNetworkCountersAndRates() async throws {
        XCTAssertNotNil(NetworkThroughputMonitor.readCounters())
        let monitor = NetworkThroughputMonitor()
        XCTAssertNil(monitor.sample())
        try await Task.sleep(for: .milliseconds(200))
        let rates = try XCTUnwrap(monitor.sample())
        XCTAssertGreaterThanOrEqual(rates.bytesInPerSecond, 0)
        XCTAssertGreaterThanOrEqual(rates.bytesOutPerSecond, 0)
    }

    func testBatteryReadingIsValidWhenPresent() {
        guard let battery = BatteryMonitor.read() else { return } // Desktop Macs have no battery.
        XCTAssertTrue((0...100).contains(battery.percentage))
        if battery.state != .discharging { XCTAssertNil(battery.minutesToEmpty) }
    }

    func testSecurityStatusReadsXProtect() {
        let status = SecurityMonitor.read()
        if FileManager.default.fileExists(atPath: SecurityMonitor.xprotectBundle.path) {
            XCTAssertNotNil(status.xprotectVersion)
        }
    }

    func testStaleXProtectNeedsAttention() {
        let old = SecurityStatus(xprotectVersion: "1", xprotectUpdated: Date().addingTimeInterval(-90 * 86_400), remediatorInstalled: true)
        XCTAssertEqual(old.definitionsAreCurrent, false)
        XCTAssertFalse(old.isProtected)
        let fresh = SecurityStatus(xprotectVersion: "1", xprotectUpdated: Date(), remediatorInstalled: true)
        XCTAssertTrue(fresh.isProtected)
    }

    func testModelNames() {
        XCTAssertEqual(MacModel.family(fromIdentifier: "MacBookPro18,3"), "MacBook Pro")
        XCTAssertEqual(MacModel.family(fromIdentifier: "Macmini9,1"), "Mac mini")
        XCTAssertEqual(MacModel.family(fromIdentifier: "Mac14,15"), "Mac")
        XCTAssertEqual(MacModel.symbol(for: "MacBook Air (15-inch, M2, 2023)"), "laptopcomputer")
        XCTAssertEqual(MacModel.symbol(for: "Mac mini (M2, 2023)"), "macmini")
    }

    func testFormatting() {
        XCTAssertEqual(MenuFormat.minutes(208), "3h 28m")
        XCTAssertEqual(MenuFormat.minutes(45), "45m")
        XCTAssertEqual(MenuFormat.mbps(245.4), "245 Mbps")
        XCTAssertEqual(MenuFormat.mbps(9.25), "9.2 Mbps")
        XCTAssertEqual(MenuFormat.rate(nil), "—")
        XCTAssertFalse(MenuFormat.rate(0).contains("Zero"))
    }

    func testWiFiSignalQuality() {
        var status = WiFiStatus(connection: .wifi, wifiPoweredOn: true, networkName: nil, rssi: -50, transmitRateMbps: nil)
        XCTAssertEqual(status.signalQuality, "Excellent")
        status.rssi = -80
        XCTAssertEqual(status.signalQuality, "Weak")
        status.rssi = nil
        XCTAssertNil(status.signalQuality)
    }

    func testSpeedTestURLs() {
        let url = SpeedTestService().downloadURL(bytes: 1_000)
        XCTAssertEqual(url.absoluteString, "https://speed.cloudflare.com/__down?bytes=1000")
        XCTAssertFalse(SpeedTestPhase.idle.isRunning)
        XCTAssertTrue(SpeedTestPhase.download(progress: 0.5, mbps: 10).isRunning)
        XCTAssertEqual(SpeedTestService.describe(URLError(.notConnectedToInternet)), "You're not connected to the internet.")
    }
}

final class MacHealthEvaluatorTests: XCTestCase {
    private func inputs(disk: Double? = 0.5, memory: MemoryPressureLevel? = .normal,
                        thermal: ProcessInfo.ThermalState = .nominal, battery: String? = nil,
                        security: SecurityStatus? = SecurityStatus(xprotectVersion: "1", xprotectUpdated: Date(), remediatorInstalled: true)) -> MacHealthInputs {
        MacHealthInputs(diskFreeFraction: disk, memoryPressure: memory, thermalState: thermal,
                        batteryCondition: battery, security: security)
    }

    func testGoodWhenEverythingIsFine() {
        let result = MacHealthEvaluator.evaluate(inputs())
        XCTAssertEqual(result.status, .good)
        XCTAssertTrue(result.reasons.isEmpty)
    }

    func testAttentionRules() {
        XCTAssertEqual(MacHealthEvaluator.evaluate(inputs(disk: 0.10)).status, .attention)
        XCTAssertEqual(MacHealthEvaluator.evaluate(inputs(memory: .warning)).status, .attention)
        XCTAssertEqual(MacHealthEvaluator.evaluate(inputs(thermal: .serious)).status, .attention)
        XCTAssertEqual(MacHealthEvaluator.evaluate(inputs(battery: "Check Battery")).status, .attention)
        XCTAssertEqual(MacHealthEvaluator.evaluate(inputs(battery: "Good")).status, .good)
        let stale = SecurityStatus(xprotectVersion: "1", xprotectUpdated: .distantPast, remediatorInstalled: true)
        XCTAssertEqual(MacHealthEvaluator.evaluate(inputs(security: stale)).status, .attention)
    }

    func testCriticalWinsOverAttention() {
        let result = MacHealthEvaluator.evaluate(inputs(disk: 0.02, memory: .warning, thermal: .critical))
        XCTAssertEqual(result.status, .critical)
        XCTAssertEqual(result.reasons.count, 3)
    }

    func testUnknownInputsDoNotRaiseAlarms() {
        XCTAssertEqual(MacHealthEvaluator.evaluate(inputs(disk: nil, memory: nil, security: nil)).status, .good)
    }
}

@MainActor
final class MenuBarDashboardRenderTests: XCTestCase {
    /// Renders the real dashboard with live readings and writes a PNG for visual review.
    func testDashboardRendersWithLiveData() async throws {
        let tree = try TempTree()
        let settings = AppSettings(defaults: UserDefaults(suiteName: "CleanWithDivzTests-\(UUID().uuidString)")!, home: tree.root)
        let app = AppState(settings: settings, history: CleanupHistoryStore(fileURL: tree.root.appendingPathComponent("h.json")))
        app.menuBar.start()
        defer { app.menuBar.stop() }
        let started = ContinuousClock.now
        while !app.menuBar.hasHealth || app.menuBar.security == nil || app.menuBar.cpu?.usage == nil {
            if ContinuousClock.now - started > .seconds(6) { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertLessThan(ContinuousClock.now - started, .seconds(3), "First readings should arrive quickly")

        XCTAssertNotNil(app.menuBar.memory)
        XCTAssertNotNil(app.menuBar.cpu?.usage)
        XCTAssertNotNil(app.menuBar.disk)
        XCTAssertNotNil(app.menuBar.security)
        XCTAssertTrue(app.menuBar.hasHealth)

        let host = NSHostingView(rootView: MenuBarDashboardView().environment(app))
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: MenuBarDashboardView.width, height: 700),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)
        XCTAssertGreaterThan(size.height, 500)
        try await Task.sleep(for: .milliseconds(500))

        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        let output = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("CleanWithDivz-menubar.png")
        try png.write(to: output)
        print("MENUBAR_SNAPSHOT \(output.path)")
    }
}
