import Darwin
import Foundation
import os

// MARK: - CPU

struct CPUReading: Sendable, Equatable {
    /// 0...1 across all cores since the previous sample; `nil` on the very first sample.
    var usage: Double?
    var coreCount: Int
    var thermalState: ProcessInfo.ThermalState
}

/// Samples CPU ticks with `host_processor_info` and reports usage as the delta between samples.
/// macOS has no supported public API for CPU temperature, so none is reported.
final class CPUMonitor: Sendable {
    private struct Ticks: Sendable { var busy: UInt64; var total: UInt64 }
    private let previous = OSAllocatedUnfairLock<Ticks?>(initialState: nil)

    init() {}

    func sample() -> CPUReading {
        let thermal = ProcessInfo.processInfo.thermalState
        let cores = ProcessInfo.processInfo.activeProcessorCount
        guard let ticks = Self.readTicks() else {
            return CPUReading(usage: nil, coreCount: cores, thermalState: thermal)
        }
        let usage: Double? = previous.withLock { last in
            defer { last = ticks }
            guard let last, ticks.total > last.total else { return nil }
            return Double(ticks.busy - last.busy) / Double(ticks.total - last.total)
        }
        return CPUReading(usage: usage.map { min(max($0, 0), 1) }, coreCount: cores, thermalState: thermal)
    }

    private static func readTicks() -> Ticks? {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &infoCount) == KERN_SUCCESS,
              let info else { return nil }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info),
                          vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride))
        }
        var busy: UInt64 = 0, total: UInt64 = 0
        for cpu in 0..<Int(cpuCount) {
            let base = Int(CPU_STATE_MAX) * cpu
            let user = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_USER)]))
            let system = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)]))
            let nice = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)]))
            let idle = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)]))
            busy += user + system + nice
            total += user + system + nice + idle
        }
        return Ticks(busy: busy, total: total)
    }
}

// MARK: - Memory

enum MemoryPressureLevel: Int, Sendable {
    case normal = 1, warning = 2, critical = 4

    var title: String {
        switch self {
        case .normal: "Normal"
        case .warning: "Elevated"
        case .critical: "Critical"
        }
    }
}

struct MemoryReading: Sendable, Equatable {
    var total: UInt64
    var appMemory: UInt64
    var wired: UInt64
    var compressed: UInt64
    /// Same definition as Activity Monitor's "Memory Used": app + wired + compressed.
    var used: UInt64 { min(total, appMemory + wired + compressed) }
    var available: UInt64 { total > used ? total - used : 0 }
    var usedFraction: Double { total > 0 ? Double(used) / Double(total) : 0 }
    /// Kernel memory pressure as a percentage (100 − `kern.memorystatus_level`).
    var pressurePercent: Int?
    var pressureLevel: MemoryPressureLevel?
}

struct AppMemoryUsage: Identifiable, Sendable, Equatable {
    var id: pid_t { pid }
    let pid: pid_t
    let name: String
    let bundleURL: URL?
    let footprint: UInt64
}

enum MemoryMonitor {
    static func read() -> MemoryReading? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let page = UInt64(getpagesize())
        let internalPages = UInt64(stats.internal_page_count)
        let purgeable = UInt64(stats.purgeable_count)
        let level: Int32? = sysctlInt("kern.memorystatus_level")
        let pressure: Int32? = sysctlInt("kern.memorystatus_vm_pressure_level")
        return MemoryReading(
            total: ProcessInfo.processInfo.physicalMemory,
            appMemory: (internalPages > purgeable ? internalPages - purgeable : 0) * page,
            wired: UInt64(stats.wire_count) * page,
            compressed: UInt64(stats.compressor_page_count) * page,
            pressurePercent: level.map { max(0, min(100, 100 - Int($0))) },
            pressureLevel: pressure.flatMap { MemoryPressureLevel(rawValue: Int($0)) }
        )
    }

    /// Physical memory footprint of a process owned by the current user (as shown by Activity Monitor).
    static func footprint(of pid: pid_t) -> UInt64? {
        var info = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        return result == 0 ? info.ri_phys_footprint : nil
    }

    static func sysctlInt(_ name: String) -> Int32? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname(name, &value, &size, nil, 0) == 0 ? value : nil
    }
}

// MARK: - Network throughput

struct NetworkThroughput: Sendable, Equatable {
    var bytesInPerSecond: Double
    var bytesOutPerSecond: Double
}

/// Reads 64-bit interface byte counters (`NET_RT_IFLIST2`) and reports per-second rates between samples.
final class NetworkThroughputMonitor: Sendable {
    private struct Sample: Sendable { var bytesIn: UInt64; var bytesOut: UInt64; var time: TimeInterval }
    private let previous = OSAllocatedUnfairLock<Sample?>(initialState: nil)

    init() {}

    func sample() -> NetworkThroughput? {
        guard let (bytesIn, bytesOut) = Self.readCounters() else { return nil }
        let now = ProcessInfo.processInfo.systemUptime
        return previous.withLock { last in
            defer { last = Sample(bytesIn: bytesIn, bytesOut: bytesOut, time: now) }
            guard let last, now > last.time, bytesIn >= last.bytesIn, bytesOut >= last.bytesOut else { return nil }
            let elapsed = now - last.time
            return NetworkThroughput(bytesInPerSecond: Double(bytesIn - last.bytesIn) / elapsed,
                                     bytesOutPerSecond: Double(bytesOut - last.bytesOut) / elapsed)
        }
    }

    func reset() { previous.withLock { $0 = nil } }

    static func readCounters() -> (UInt64, UInt64)? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, 6, nil, &length, nil, 0) == 0, length > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, 6, &buffer, &length, nil, 0) == 0 else { return nil }
        var bytesIn: UInt64 = 0, bytesOut: UInt64 = 0
        buffer.withUnsafeBytes { raw in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                guard header.ifm_msglen > 0 else { break }
                if Int32(header.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= length {
                    let info = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    if info.ifm_flags & IFF_LOOPBACK == 0 {
                        bytesIn += info.ifm_data.ifi_ibytes
                        bytesOut += info.ifm_data.ifi_obytes
                    }
                }
                offset += Int(header.ifm_msglen)
            }
        }
        return (bytesIn, bytesOut)
    }
}

/// Lock-protected counter shared by concurrent speed-test streams.
final class AtomicInt64: Sendable {
    private let state = OSAllocatedUnfairLock<Int64>(initialState: 0)
    init() {}
    func add(_ value: Int64) { state.withLock { $0 += value } }
    var value: Int64 { state.withLock { $0 } }
}
