import Foundation

/// Runs heavy work off the main actor while still propagating cancellation from the caller.
func runDetached<T: Sendable>(
    priority: TaskPriority = .userInitiated,
    _ operation: @escaping @Sendable () async throws -> T
) async throws -> T {
    let task = Task.detached(priority: priority, operation: operation)
    return try await withTaskCancellationHandler {
        try await task.value
    } onCancel: {
        task.cancel()
    }
}

extension Array where Element: Sendable {
    /// Maps elements concurrently with bounded parallelism, preserving order.
    func concurrentMap<T: Sendable>(
        maxConcurrency: Int = 8,
        _ transform: @escaping @Sendable (Element) async throws -> T
    ) async throws -> [T] {
        guard !isEmpty else { return [] }
        let items = self
        var results = [T?](repeating: nil, count: items.count)
        try await withThrowingTaskGroup(of: (Int, T).self) { group in
            var next = 0
            let width = Swift.max(1, Swift.min(maxConcurrency, items.count))
            for _ in 0..<width {
                let index = next
                group.addTask { (index, try await transform(items[index])) }
                next += 1
            }
            while let (index, value) = try await group.next() {
                results[index] = value
                if next < items.count {
                    let index = next
                    group.addTask { (index, try await transform(items[index])) }
                    next += 1
                }
            }
        }
        return results.map { $0! }
    }
}
