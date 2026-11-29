import Foundation
import os

/// Thread-safe progress counters shared between a background scan and the UI.
/// Scanners write to it from any thread; view models poll `snapshot` on a timer
/// so the main thread is never flooded with per-file updates.
final class ScanCounter: Sendable {
    struct Snapshot: Sendable, Equatable {
        var files = 0
        var folders = 0
        var bytes: Int64 = 0
        var errors = 0
        var currentPath = ""
        var fraction: Double = 0
    }

    private let state = OSAllocatedUnfairLock(initialState: Snapshot())

    init() {}

    var snapshot: Snapshot { state.withLock { $0 } }

    func reset() { state.withLock { $0 = Snapshot() } }

    func recordFile(bytes: Int64) {
        state.withLock {
            $0.files += 1
            $0.bytes += bytes
        }
    }

    func recordFolder(_ path: String) {
        state.withLock {
            $0.folders += 1
            $0.currentPath = path
        }
    }

    func recordError() { state.withLock { $0.errors += 1 } }

    func setCurrentPath(_ path: String) { state.withLock { $0.currentPath = path } }

    func setFraction(_ value: Double) { state.withLock { $0.fraction = min(max(value, 0), 1) } }

    func advanceFraction(by delta: Double) {
        state.withLock { $0.fraction = min(max($0.fraction + delta, 0), 1) }
    }
}

/// Minimal lock-protected integer used for error tallies inside a single walk.
final class AtomicCount: Sendable {
    private let state = OSAllocatedUnfairLock(initialState: 0)
    init() {}
    func increment() { state.withLock { $0 += 1 } }
    var value: Int { state.withLock { $0 } }
}
