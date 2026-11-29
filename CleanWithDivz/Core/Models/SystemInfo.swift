import Foundation

/// Real information about this Mac, read from the system at launch.
struct SystemInfo: Sendable, Equatable {
    let deviceName: String
    let osVersion: String
    let modelIdentifier: String
    let chip: String
    let memory: Int64

    static func current() -> SystemInfo {
        let process = ProcessInfo.processInfo
        let v = process.operatingSystemVersion
        let version = v.patchVersion > 0
            ? "macOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
            : "macOS \(v.majorVersion).\(v.minorVersion)"
        return SystemInfo(
            deviceName: Host.current().localizedName ?? process.hostName,
            osVersion: version,
            modelIdentifier: sysctlString("hw.model") ?? "Mac",
            chip: sysctlString("machdep.cpu.brand_string") ?? "Unknown processor",
            memory: Int64(process.physicalMemory)
        )
    }

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        let value = String(cString: buffer).trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : value
    }
}
