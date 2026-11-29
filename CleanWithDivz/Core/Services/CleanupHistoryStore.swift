import Foundation
import Observation

/// Persistent log of every cleanup, stored as JSON in Application Support.
@MainActor
@Observable
final class CleanupHistoryStore {
    private(set) var records: [CleanupRecord] = []
    @ObservationIgnored private let fileURL: URL
    static let maximumRecords = 500

    nonisolated static var defaultURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("CleanWithDivz/cleanup-history.json")
    }

    init(fileURL: URL = CleanupHistoryStore.defaultURL) {
        self.fileURL = fileURL
        load()
    }

    var totalRecovered: Int64 { records.reduce(0) { $0 + $1.bytes } }

    func record(_ outcome: RemovalOutcome, source: CleanupSource, summary: String) {
        guard !outcome.removed.isEmpty || !outcome.failed.isEmpty else { return }
        let record = CleanupRecord(
            date: Date(), source: source, summary: summary, itemCount: outcome.removed.count,
            failedCount: outcome.failed.count, bytes: outcome.bytesRecovered, mode: outcome.mode)
        records.insert(record, at: 0)
        if records.count > Self.maximumRecords { records.removeLast(records.count - Self.maximumRecords) }
        save()
    }

    func clear() {
        records = []
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        records = (try? JSONDecoder().decode([CleanupRecord].self, from: data)) ?? []
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(records).write(to: fileURL, options: .atomic)
        } catch {
            NSLog("CleanWithDivz: failed to save cleanup history: \(error.localizedDescription)")
        }
    }
}
