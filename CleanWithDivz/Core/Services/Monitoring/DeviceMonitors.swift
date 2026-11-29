import CoreWLAN
import Foundation
import IOBluetooth
import IOKit
import IOKit.ps
import Network
import Observation

// MARK: - Battery

struct BatteryReading: Sendable, Equatable {
    enum State: Sendable, Equatable {
        case charging, discharging, charged, pluggedInNotCharging
    }

    var percentage: Int
    var state: State
    /// Minutes, when macOS has an estimate (nil while "calculating").
    var minutesToEmpty: Int?
    var minutesToFull: Int?
    var condition: String?
    var lowPowerMode: Bool
}

enum BatteryMonitor {
    /// `nil` means the Mac has no internal battery.
    static func read() -> BatteryReading? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  description[kIOPSIsPresentKey] as? Bool ?? true else { continue }
            let current = description[kIOPSCurrentCapacityKey] as? Int ?? 0
            let maximum = max(description[kIOPSMaxCapacityKey] as? Int ?? 100, 1)
            let onAC = description[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            let charging = description[kIOPSIsChargingKey] as? Bool ?? false
            let charged = description[kIOPSIsChargedKey] as? Bool ?? false
            let state: BatteryReading.State = charging ? .charging : charged ? .charged : onAC ? .pluggedInNotCharging : .discharging
            let toEmpty = description[kIOPSTimeToEmptyKey] as? Int
            let toFull = description[kIOPSTimeToFullChargeKey] as? Int
            return BatteryReading(
                percentage: min(100, Int((Double(current) / Double(maximum) * 100).rounded())),
                state: state,
                minutesToEmpty: state == .discharging ? toEmpty.flatMap { $0 > 0 ? $0 : nil } : nil,
                minutesToFull: state == .charging ? toFull.flatMap { $0 > 0 ? $0 : nil } : nil,
                condition: description["BatteryHealthCondition"] as? String,
                lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled
            )
        }
        return nil
    }
}

// MARK: - Wi-Fi & connectivity

struct WiFiStatus: Sendable, Equatable {
    enum Connection: Sendable, Equatable {
        case wifi, ethernet, other, offline
    }

    var connection: Connection
    var wifiPoweredOn: Bool?
    /// Only available when the user has granted Location Services (never requested by this app).
    var networkName: String?
    var rssi: Int?
    var transmitRateMbps: Double?

    var signalQuality: String? {
        guard let rssi, rssi < 0 else { return nil }
        switch rssi {
        case -55...0: return "Excellent"
        case -67 ..< -55: return "Good"
        case -75 ..< -67: return "Fair"
        default: return "Weak"
        }
    }
}

/// Observes reachability with `NWPathMonitor` and reads Wi-Fi details from CoreWLAN.
@MainActor
@Observable
final class ConnectivityMonitor {
    private(set) var connection: WiFiStatus.Connection = .offline
    private(set) var isSatisfied = false
    @ObservationIgnored private var monitor: NWPathMonitor?

    func start() {
        guard monitor == nil else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let connection: WiFiStatus.Connection
            if path.status != .satisfied { connection = .offline }
            else if path.usesInterfaceType(.wifi) { connection = .wifi }
            else if path.usesInterfaceType(.wiredEthernet) { connection = .ethernet }
            else { connection = .other }
            let satisfied = path.status == .satisfied
            Task { @MainActor in
                self?.connection = connection
                self?.isSatisfied = satisfied
            }
        }
        monitor.start(queue: DispatchQueue(label: "CleanWithDivz.path"))
        self.monitor = monitor
    }

    func stop() {
        monitor?.cancel()
        monitor = nil
    }

    func wifiStatus() -> WiFiStatus {
        let interface = CWWiFiClient.shared().interface()
        let poweredOn = interface?.powerOn()
        let rssi = interface?.rssiValue()
        let rate = interface?.transmitRate()
        return WiFiStatus(
            connection: connection,
            wifiPoweredOn: poweredOn,
            networkName: interface?.ssid(),
            rssi: connection == .wifi ? rssi.flatMap { $0 == 0 ? nil : $0 } : nil,
            transmitRateMbps: connection == .wifi ? rate.flatMap { $0 > 0 ? $0 : nil } : nil)
    }
}

// MARK: - Bluetooth

struct BluetoothDeviceInfo: Identifiable, Sendable, Equatable {
    enum Kind: Sendable { case headphones, keyboard, mouse, trackpad, controller, phone, other }

    var id: String
    var name: String
    var kind: Kind
    /// Only set when macOS exposes it (Apple keyboards, mice and trackpads publish it in the I/O Registry).
    var batteryPercent: Int?

    var symbol: String {
        switch kind {
        case .headphones: name.localizedCaseInsensitiveContains("airpods") ? "airpodspro" : "headphones"
        case .keyboard: "keyboard"
        case .mouse: "magicmouse"
        case .trackpad: "rectangle.and.hand.point.up.left"
        case .controller: "gamecontroller"
        case .phone: "iphone"
        case .other: "dot.radiowaves.left.and.right"
        }
    }
}

struct BluetoothSnapshot: Sendable, Equatable {
    var poweredOn: Bool
    var devices: [BluetoothDeviceInfo]
}

enum BluetoothMonitor {
    /// Connected devices from IOBluetooth. Battery levels come from the I/O Registry when published.
    static func read() -> BluetoothSnapshot {
        let poweredOn = IOBluetoothHostController.default()?.powerState == kBluetoothHCIPowerStateON
        guard poweredOn else { return BluetoothSnapshot(poweredOn: false, devices: []) }
        let batteries = registryBatteryLevels()
        let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        let devices = paired.filter { $0.isConnected() }.map { device -> BluetoothDeviceInfo in
            let name = device.name ?? device.nameOrAddress ?? "Bluetooth Device"
            return BluetoothDeviceInfo(
                id: device.addressString ?? name,
                name: name,
                kind: kind(major: device.deviceClassMajor, minor: device.deviceClassMinor, name: name),
                batteryPercent: batteries[name])
        }
        return BluetoothSnapshot(poweredOn: true, devices: devices.sorted { $0.name < $1.name })
    }

    static func kind(major: BluetoothDeviceClassMajor, minor: BluetoothDeviceClassMinor, name: String) -> BluetoothDeviceInfo.Kind {
        switch Int(major) {
        case Int(kBluetoothDeviceClassMajorAudio): return .headphones
        case Int(kBluetoothDeviceClassMajorPhone): return .phone
        case Int(kBluetoothDeviceClassMajorPeripheral):
            let lower = name.lowercased()
            if lower.contains("trackpad") { return .trackpad }
            if lower.contains("mouse") { return .mouse }
            if lower.contains("controller") || lower.contains("gamepad") { return .controller }
            if minor & 0x10 != 0 || lower.contains("keyboard") { return .keyboard }
            return .mouse
        default:
            return name.localizedCaseInsensitiveContains("airpods") ? .headphones : .other
        }
    }

    /// Reads `BatteryPercent` published by Apple HID accessories, keyed by product name.
    private static func registryBatteryLevels() -> [String: Int] {
        var result: [String: Int] = [:]
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleDeviceManagementHIDEventService"),
                                           &iterator) == KERN_SUCCESS else { return result }
        defer { IOObjectRelease(iterator) }
        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            guard let percent = IORegistryEntryCreateCFProperty(service, "BatteryPercent" as CFString, kCFAllocatorDefault, 0)?
                    .takeRetainedValue() as? Int,
                  let product = IORegistryEntryCreateCFProperty(service, "Product" as CFString, kCFAllocatorDefault, 0)?
                    .takeRetainedValue() as? String else { continue }
            result[product] = percent
        }
        return result
    }
}

// MARK: - Security (macOS built-in protection only)

struct SecurityStatus: Sendable, Equatable {
    /// Version of Apple's XProtect malware definitions, if installed.
    var xprotectVersion: String?
    var xprotectUpdated: Date?
    var remediatorInstalled: Bool

    static let staleAfter: TimeInterval = 60 * 86_400

    var definitionsAreCurrent: Bool? {
        guard let xprotectUpdated else { return nil }
        return Date().timeIntervalSince(xprotectUpdated) < Self.staleAfter
    }

    var isProtected: Bool { xprotectVersion != nil && definitionsAreCurrent != false }
}

enum SecurityMonitor {
    static let xprotectBundle = URL(fileURLWithPath: "/Library/Apple/System/Library/CoreServices/XProtect.bundle")
    static let remediator = URL(fileURLWithPath: "/Library/Apple/System/Library/CoreServices/XProtect.app")

    static func read() -> SecurityStatus {
        let plist = xprotectBundle.appendingPathComponent("Contents/Info.plist")
        var version: String?
        if let data = try? Data(contentsOf: plist),
           let info = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] {
            version = info["CFBundleShortVersionString"] as? String
        }
        let updated = (try? plist.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        return SecurityStatus(xprotectVersion: version, xprotectUpdated: updated,
                              remediatorInstalled: remediator.existsWithoutFollowingLinks)
    }
}

// MARK: - Model name

enum MacModel {
    /// Marketing name such as "MacBook Air (15-inch, M2, 2023)" from the I/O Registry, when published.
    static func marketingName() -> String? {
        let entry = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/product")
        guard entry != 0 else { return nil }
        defer { IOObjectRelease(entry) }
        guard let data = IORegistryEntryCreateCFProperty(entry, "product-name" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? Data else { return nil }
        let name = String(decoding: data.filter { $0 != 0 }, as: UTF8.self).trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }

    /// Readable family from an identifier like "MacBookPro18,3" when no marketing name exists (Intel Macs).
    static func family(fromIdentifier identifier: String) -> String {
        let letters = identifier.prefix { !$0.isNumber && $0 != "," }
        switch letters {
        case "MacBookPro": return "MacBook Pro"
        case "MacBookAir": return "MacBook Air"
        case "MacBook": return "MacBook"
        case "Macmini": return "Mac mini"
        case "MacPro": return "Mac Pro"
        case "iMac": return "iMac"
        case "iMacPro": return "iMac Pro"
        default: return "Mac"
        }
    }

    static func symbol(for name: String) -> String {
        let lower = name.lowercased()
        if lower.contains("book") { return "laptopcomputer" }
        if lower.contains("mini") { return "macmini" }
        if lower.contains("studio") { return "macstudio" }
        if lower.contains("pro") && !lower.contains("book") { return "macpro.gen3" }
        return "desktopcomputer"
    }
}
