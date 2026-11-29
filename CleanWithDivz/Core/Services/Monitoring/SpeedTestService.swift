import Foundation

struct SpeedTestResult: Sendable, Equatable {
    let downloadMbps: Double
    let uploadMbps: Double
    let latencyMs: Double
    let date: Date
}

enum SpeedTestPhase: Sendable, Equatable {
    case idle
    case latency
    case download(progress: Double, mbps: Double)
    case upload(progress: Double, mbps: Double)
    case finished(SpeedTestResult)
    case failed(String)

    var isRunning: Bool {
        switch self {
        case .latency, .download, .upload: true
        default: false
        }
    }
}

enum SpeedTestError: LocalizedError {
    case offline, badResponse(Int), noData

    var errorDescription: String? {
        switch self {
        case .offline: "You're not connected to the internet."
        case .badResponse(let code): "The speed test server responded with an error (\(code))."
        case .noData: "No data could be transferred."
        }
    }
}

/// Measures real throughput against Cloudflare's public speed-test endpoints (speed.cloudflare.com).
///
/// Several parallel streams transfer data for a fixed time; chunk sizes grow on fast links so the
/// measurement isn't dominated by request overhead. Only random test bytes are sent — no user data.
struct SpeedTestService: Sendable {
    var baseURL = URL(string: "https://speed.cloudflare.com")!
    var downloadDuration: TimeInterval = 8
    var uploadDuration: TimeInterval = 6
    var streams = 4

    static let host = "speed.cloudflare.com"

    func run(update: @escaping @Sendable (SpeedTestPhase) -> Void) async throws -> SpeedTestResult {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 20
        configuration.httpMaximumConnectionsPerHost = streams
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }

        update(.latency)
        let latency = try await measureLatency(session)

        let download = try await measureThroughput(duration: downloadDuration) { size in
            let (data, response) = try await session.data(from: downloadURL(bytes: size))
            try Self.check(response)
            return Int64(data.count)
        } progress: { update(.download(progress: $0, mbps: $1)) }

        let payload = Data((0..<4_000_000).map { _ in UInt8.random(in: 0...255) })
        let upload = try await measureThroughput(duration: uploadDuration, maxChunk: payload.count) { size in
            var request = URLRequest(url: baseURL.appendingPathComponent("__up"))
            request.httpMethod = "POST"
            request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            let body = payload.prefix(size)
            let (_, response) = try await session.upload(for: request, from: body)
            try Self.check(response)
            return Int64(body.count)
        } progress: { update(.upload(progress: $0, mbps: $1)) }

        let result = SpeedTestResult(downloadMbps: download, uploadMbps: upload, latencyMs: latency, date: Date())
        update(.finished(result))
        return result
    }

    func downloadURL(bytes: Int) -> URL {
        var components = URLComponents(url: baseURL.appendingPathComponent("__down"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "bytes", value: String(bytes))]
        return components.url!
    }

    private func measureLatency(_ session: URLSession) async throws -> Double {
        var samples: [Double] = []
        for _ in 0..<5 {
            try Task.checkCancellation()
            let start = ContinuousClock.now
            let (_, response) = try await session.data(from: downloadURL(bytes: 0))
            try Self.check(response)
            samples.append(Self.seconds(ContinuousClock.now - start) * 1000)
        }
        return samples.sorted()[samples.count / 2]
    }

    /// Runs `streams` parallel loops of `transfer` until `duration` elapses; returns megabits per second.
    private func measureThroughput(
        duration: TimeInterval,
        maxChunk: Int = 25_000_000,
        transfer: @escaping @Sendable (Int) async throws -> Int64,
        progress: @escaping @Sendable (Double, Double) -> Void
    ) async throws -> Double {
        let bytes = AtomicInt64()
        let start = ContinuousClock.now
        let deadline = start + .milliseconds(Int(duration * 1000))
        let streams = streams

        let reporter = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                let elapsed = Self.seconds(ContinuousClock.now - start)
                guard elapsed > 0 else { continue }
                progress(min(elapsed / duration, 1), Double(bytes.value) * 8 / elapsed / 1_000_000)
            }
        }
        defer { reporter.cancel() }

        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<streams {
                group.addTask {
                    var chunk = min(500_000, maxChunk)
                    while ContinuousClock.now < deadline {
                        try Task.checkCancellation()
                        let requestStart = ContinuousClock.now
                        bytes.add(try await transfer(chunk))
                        if ContinuousClock.now - requestStart < .milliseconds(700) { chunk = min(chunk * 4, maxChunk) }
                    }
                }
            }
            try await group.waitForAll()
        }

        let elapsed = Self.seconds(ContinuousClock.now - start)
        guard bytes.value > 0, elapsed > 0 else { throw SpeedTestError.noData }
        return Double(bytes.value) * 8 / elapsed / 1_000_000
    }

    static func check(_ response: URLResponse) throws {
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw SpeedTestError.badResponse(http.statusCode)
        }
    }

    static func seconds(_ duration: Duration) -> Double {
        let parts = duration.components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }

    static func describe(_ error: Error) -> String {
        if let error = error as? SpeedTestError { return error.localizedDescription }
        if let error = error as? URLError {
            switch error.code {
            case .notConnectedToInternet: return "You're not connected to the internet."
            case .networkConnectionLost: return "The connection dropped during the test."
            case .timedOut: return "The test timed out. Your connection may be unstable."
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed: return "Couldn't reach \(host)."
            default: return error.localizedDescription
            }
        }
        return error.localizedDescription
    }
}
