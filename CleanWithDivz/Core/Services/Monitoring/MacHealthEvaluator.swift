import Foundation

enum MacHealthStatus: Sendable, Equatable {
    case good, attention, critical

    var title: String {
        switch self {
        case .good: "Good"
        case .attention: "Attention Required"
        case .critical: "Critical"
        }
    }
}

struct MacHealthInputs: Sendable {
    var diskFreeFraction: Double?
    var memoryPressure: MemoryPressureLevel?
    var thermalState: ProcessInfo.ThermalState
    var batteryCondition: String?
    var security: SecurityStatus?
}

/// Derives an overall status from live readings. Each rule explains itself in `reasons`.
enum MacHealthEvaluator {
    static func evaluate(_ inputs: MacHealthInputs) -> (status: MacHealthStatus, reasons: [String]) {
        var status = MacHealthStatus.good
        var reasons: [String] = []
        func flag(_ level: MacHealthStatus, _ reason: String) {
            reasons.append(reason)
            if level == .critical || (level == .attention && status == .good) { status = level }
        }

        if let free = inputs.diskFreeFraction {
            if free < 0.05 { flag(.critical, "Startup disk is almost full") }
            else if free < 0.15 { flag(.attention, "Startup disk is low on space") }
        }
        switch inputs.memoryPressure {
        case .critical: flag(.critical, "Memory pressure is critical")
        case .warning: flag(.attention, "Memory pressure is elevated")
        default: break
        }
        switch inputs.thermalState {
        case .critical: flag(.critical, "Mac is overheating")
        case .serious: flag(.attention, "Mac is running hot")
        default: break
        }
        if let condition = inputs.batteryCondition, !condition.isEmpty,
           !["good", "normal"].contains(condition.lowercased()) {
            flag(.attention, "Battery: \(condition)")
        }
        if let security = inputs.security {
            if security.xprotectVersion == nil { flag(.attention, "XProtect definitions not found") }
            else if security.definitionsAreCurrent == false { flag(.attention, "XProtect definitions are out of date") }
        }
        return (status, reasons)
    }
}
