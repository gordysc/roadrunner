import Foundation

/// The steps of a test, in order.
public enum SpeedTestPhase: String, Codable, Sendable {
    /// Finding which server answers.
    case connecting
    /// Pinging the idle connection.
    case latency
    /// Measuring download speed.
    case download
    /// Measuring upload speed.
    case upload
}

/// Knobs for a test run.
public struct SpeedTestConfiguration: Sendable {
    /// Which servers to test against.
    public var provider: SpeedTestProvider = .apple
    /// Where Apple publishes its test URLs. Free, and needs no key.
    public var appleConfigURL = URL(string: "https://mensura.cdn-apple.com/api/v1/gm/config")!
    /// Cloudflare's speed test site. Free, and needs no key.
    public var cloudflareURL = URL(string: "https://speed.cloudflare.com")!
    /// How many idle pings to take.
    public var latencySamples = 15
    /// How long each of the download and upload tests runs, in seconds.
    public var transferDuration: TimeInterval = 10
    /// Seconds at the start of each transfer to leave out of the result.
    public var warmup: TimeInterval = 2
    /// How many requests run at once in each transfer.
    ///
    /// One TCP stream rarely fills a fast link, so tests run several in parallel.
    public var streams = 6
    /// Bytes per Cloudflare download request. A stream asks again when one
    /// finishes. (Apple's download is one fixed 4 GB file.)
    ///
    /// Cloudflare rate-limits large downloads: after a few heavy tests, any
    /// request for 10 MB or more gets HTTP 429 for a while, but smaller
    /// requests still work. So every request stays under 10 MB.
    public var downloadChunkBytes = 9_000_000
    /// Bytes per upload request.
    public var uploadChunkBytes = 25_000_000
    /// How often to read the byte count and update the gauge, in seconds.
    public var sampleInterval: TimeInterval = 0.1
    /// How often to ping during a transfer, in seconds.
    public var loadedPingInterval: TimeInterval = 1

    /// Makes the default configuration.
    ///
    /// Every property has a default value, so this initialiser needs no
    /// arguments. Callers change what they need afterwards.
    public init() {}
}

/// Something that happened during a test, sent to the UI as it happens.
public enum SpeedTestEvent: Sendable {
    /// The server is known.
    case server(ServerInfo)
    /// A new phase started.
    case phase(SpeedTestPhase)
    /// One idle ping came back, in milliseconds. `index` counts from 0 up to `total`.
    case ping(ms: Double, index: Int, total: Int)
    /// The idle pings are done.
    case idleLatency(LatencyStats)
    /// A live reading during a transfer.
    case throughput(Direction, elapsed: TimeInterval, mbps: Double)
    /// One ping during a transfer came back, in milliseconds.
    case loadedPing(Direction, ms: Double)
    /// A transfer finished.
    case transfer(Direction, TransferSummary)
    /// The whole test finished. This is always the last event.
    case finished(SpeedTestResult)
}

/// Runs a speed test against Apple's or Cloudflare's test servers.
///
/// First it looks up the server's URLs (see ``Endpoints``). Then three steps:
///
/// 1. **Latency**: request a tiny reply over and over on a warm connection.
/// 2. **Download**: several streams fetch a large reply for a fixed time,
///    while a separate connection keeps pinging.
/// 3. **Upload**: the same, POSTing data.
///
/// A `struct`: it holds only settings. Each `run()` builds its own sessions,
/// so two runs never share state.
public struct SpeedTest: Sendable {
    /// The settings for every run.
    public let configuration: SpeedTestConfiguration

    /// Makes a runner.
    ///
    /// - Parameter configuration: The settings. Defaults to ``SpeedTestConfiguration/init()``.
    public init(configuration: SpeedTestConfiguration = SpeedTestConfiguration()) {
        self.configuration = configuration
    }

    /// Starts a test and returns its events.
    ///
    /// An `AsyncThrowingStream` is a sequence that delivers values over time.
    /// The caller loops over it with `for try await event in test.run()`. The
    /// loop ends after `.finished`, or throws if the test fails.
    ///
    /// Stopping the loop early (or cancelling the task running it) cancels the test.
    ///
    /// - Returns: The event stream.
    public func run() -> AsyncThrowingStream<SpeedTestEvent, any Error> {
        AsyncThrowingStream { continuation in
            // `Task { }` starts concurrent work that outlives this closure.
            let task = Task {
                do {
                    let result = try await perform { continuation.yield($0) }
                    continuation.yield(.finished(result))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            // Runs when the consumer stops listening, for any reason.
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: - Steps

    /// Runs every step in order.
    ///
    /// - Parameter emit: Called with each event. `@Sendable` because it's
    ///   called from several concurrent child tasks.
    /// - Returns: The finished result.
    /// - Throws: A network error, or `CancellationError` if cancelled.
    private func perform(emit: @escaping @Sendable (SpeedTestEvent) -> Void) async throws -> SpeedTestResult {
        emit(.phase(.connecting))
        let endpoints = try await resolveEndpoints()
        if let server = endpoints.server { emit(.server(server)) }

        emit(.phase(.latency))
        let idle = try await measureIdleLatency(endpoints, emit: emit)
        emit(.idleLatency(idle))

        emit(.phase(.download))
        let download = try await measureTransfer(.download, endpoints, emit: emit)
        emit(.transfer(.download, download))

        emit(.phase(.upload))
        let upload = try await measureTransfer(.upload, endpoints, emit: emit)
        emit(.transfer(.upload, upload))

        return SpeedTestResult(idleLatency: idle, download: download, upload: upload, server: endpoints.server)
    }

    /// Works out the URLs for this run.
    ///
    /// - Returns: The endpoints for ``SpeedTestConfiguration/provider``.
    /// - Throws: For Apple, a network or decoding error if the config can't be
    ///   read: without it there are no URLs to test.
    private func resolveEndpoints() async throws -> Endpoints {
        switch configuration.provider {
        case .apple:
            let (data, response) = try await URLSession.shared.data(from: configuration.appleConfigURL)
            if let status = (response as? HTTPURLResponse)?.statusCode, !(200..<300).contains(status) {
                throw BadStatus(code: status)
            }
            return try Endpoints.apple(config: data)
        case .cloudflare:
            // `try?` turns a thrown error into `nil`. Knowing the data centre
            // is nice to have; the test can still run without it.
            // `.0` is the first element of the (data, response) tuple.
            let traceURL = configuration.cloudflareURL.appending(path: "cdn-cgi/trace")
            let trace = try? await URLSession.shared.data(from: traceURL).0
            return Endpoints.cloudflare(
                base: configuration.cloudflareURL,
                downloadBytes: configuration.downloadChunkBytes,
                server: trace.flatMap { ServerInfo(trace: String(decoding: $0, as: UTF8.self)) }
            )
        }
    }

    /// Takes the idle pings.
    ///
    /// - Parameters:
    ///   - endpoints: The URLs for this run.
    ///   - emit: Receives a `.ping` event per sample.
    /// - Returns: The summary.
    /// - Throws: ``BadStatus`` if the server refuses a ping, or the last
    ///   network error if more than half the pings are lost.
    private func measureIdleLatency(_ endpoints: Endpoints, emit: @Sendable (SpeedTestEvent) -> Void) async throws -> LatencyStats {
        let session = URLSession(configuration: Self.sessionConfiguration(connections: 1, timeout: 3))
        // `defer` runs when the function exits, however it exits, so the
        // session is always torn down. Sessions hold their delegate and
        // connections until invalidated.
        defer { session.invalidateAndCancel() }

        // The first request pays for DNS, TCP and TLS. Throw it away so every
        // sample below runs on the same open connection. `try?` ignores a
        // failure here: the loop below tolerates lost pings anyway.
        _ = try? await ping(endpoints.ping, on: session)

        var samples: [Double] = []
        var lost = 0
        let total = configuration.latencySamples
        for index in 0..<total {
            try Task.checkCancellation()
            do {
                let ms = try await ping(endpoints.ping, on: session)
                samples.append(ms)
                emit(.ping(ms: ms, index: index, total: total))
            } catch let refusal as BadStatus {
                // `catch let … as` matches only that error type. The server
                // answered and said no (such as 429), so retrying won't help.
                throw refusal
            } catch {
                // Now and then a ping stalls until it times out. One lost
                // ping shouldn't sink the test; only give up if most are lost.
                try Task.checkCancellation()
                lost += 1
                if lost > total / 2 { throw error }
            }
        }
        guard let stats = LatencyStats(samples: samples) else {
            throw URLError(.cannotParseResponse)
        }
        return stats
    }

    /// Measures one round trip.
    ///
    /// - Parameters:
    ///   - url: A URL with a tiny reply.
    ///   - session: The session to send it on.
    /// - Returns: The round trip in milliseconds, less the time the server
    ///   says it spent before replying.
    /// - Throws: A network error.
    private func ping(_ url: URL, on session: URLSession) async throws -> Double {
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData

        let collector = MetricsCollector()
        let clock = ContinuousClock()
        let start = clock.now
        // Passing `delegate:` gives this one request its own delegate, used
        // here to collect its timing metrics.
        let (_, response) = try await session.data(for: request, delegate: collector)
        let wallClock = (clock.now - start).milliseconds

        // An error reply (such as 429, rate limited) comes back fast, and
        // would pass for a great ping if we didn't check.
        if let status = (response as? HTTPURLResponse)?.statusCode, !(200..<300).contains(status) {
            throw BadStatus(code: status)
        }

        // Prefer the precise metric; fall back to our own stopwatch.
        var ms = collector.timeToFirstByte ?? wallClock
        // `as?` is a conditional cast: `nil` if the response isn't HTTP.
        // Only Cloudflare sends this header; for Apple nothing is subtracted.
        if let header = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Server-Timing") {
            ms -= ServerTiming.totalMilliseconds(header)
        }
        // Server timing is coarse, so the subtraction can overshoot on a very
        // close server. Never report less than a tenth of a millisecond.
        return max(ms, 0.1)
    }

    /// Runs a download or upload for ``SpeedTestConfiguration/transferDuration``.
    ///
    /// - Parameters:
    ///   - direction: Which way to move data.
    ///   - endpoints: The URLs for this run.
    ///   - emit: Receives `.throughput` and `.loadedPing` events.
    /// - Returns: The summary.
    /// - Throws: The first network error any stream hits.
    private func measureTransfer(
        _ direction: Direction,
        _ endpoints: Endpoints,
        emit: @escaping @Sendable (SpeedTestEvent) -> Void
    ) async throws -> TransferSummary {
        let counter = TransferCounter()
        // One session per stream. Each session keeps its own connections, so
        // every stream gets its own TCP connection. With one shared session,
        // HTTP/2 would carry all the streams over a single connection, and
        // one TCP connection often can't fill a fast uplink.
        let sessions = (0..<configuration.streams).map { _ in
            URLSession(configuration: Self.sessionConfiguration(connections: 1), delegate: counter, delegateQueue: nil)
        }
        // Loaded pings use their own session too, so they don't wait in line
        // behind the bulk data.
        let pingSession = URLSession(configuration: Self.sessionConfiguration(connections: 1, timeout: 5))
        /// Tears down every session, which also cancels their running requests.
        let invalidateAll = {
            sessions.forEach { $0.invalidateAndCancel() }
            pingSession.invalidateAndCancel()
        }
        defer { invalidateAll() }

        // Build the upload body once and share it. `Data` is copy-on-write,
        // so handing it to each request doesn't copy the bytes.
        let payload = direction == .upload ? Data(count: configuration.uploadChunkBytes) : Data()
        // Capture plain values, not `self`, in the child tasks below.
        let config = configuration

        var meter = ThroughputMeter(warmup: config.warmup)

        // A task group runs child tasks in parallel and waits for all of them
        // before returning. Here, each child returns the loaded pings it took
        // (the transfer streams return none).
        let loaded = try await withThrowingTaskGroup(of: [Double].self) { group in
            // Every session gets `endpoints.requestsPerStream` workers. Each worker keeps
            // one request in flight until cancelled.
            for session in sessions {
                for _ in 0..<endpoints.requestsPerStream {
                    group.addTask {
                        while !Task.isCancelled {
                            let task = Self.makeTask(direction, endpoints: endpoints, session: session, payload: payload)
                            do {
                                try await counter.run(task)
                            } catch {
                                // A cancel at the deadline is expected. Real errors
                                // are recorded by the counter and checked below.
                                break
                            }
                        }
                        return []
                    }
                }
            }

            group.addTask {
                var samples: [Double] = []
                while !Task.isCancelled {
                    // `try?`: a failed ping during a transfer is skipped, not fatal.
                    if let ms = try? await ping(endpoints.ping, on: pingSession) {
                        samples.append(ms)
                        emit(.loadedPing(direction, ms: ms))
                    }
                    try? await Task.sleep(for: .seconds(config.loadedPingInterval))
                }
                return samples
            }

            // Meanwhile, this task samples the byte count until the deadline.
            let clock = ContinuousClock()
            let start = clock.now
            while true {
                try await Task.sleep(for: .seconds(config.sampleInterval))
                if let error = counter.firstError { throw error }
                let elapsed = (clock.now - start).seconds
                meter.record(elapsed: elapsed, totalBytes: counter.total(for: direction))
                emit(.throughput(direction, elapsed: elapsed, mbps: meter.rollingMbps()))
                if elapsed >= config.transferDuration { break }
            }

            // Time's up: stop every child, then gather what they return.
            group.cancelAll()
            invalidateAll()
            // A task group is itself an async sequence of its children's results.
            var pings: [Double] = []
            for try await childPings in group {
                pings += childPings
            }
            return pings
        }

        return TransferSummary(
            mbps: meter.resultMbps,
            bytes: meter.totalBytes,
            loadedLatency: LatencyStats(samples: loaded)
        )
    }

    // MARK: - Helpers

    /// A session configuration for test traffic.
    ///
    /// *Ephemeral* means no disk cache, cookies or credentials are kept. A
    /// cached reply would measure the disk, not the network.
    ///
    /// - Parameters:
    ///   - connections: The most connections to open to the server at once.
    ///   - timeout: Seconds a request may wait for data before it fails.
    private static func sessionConfiguration(connections: Int, timeout: TimeInterval = 30) -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.httpMaximumConnectionsPerHost = connections
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.timeoutIntervalForRequest = timeout
        return config
    }

    /// Makes one download or upload request.
    ///
    /// - Parameters:
    ///   - direction: Which kind of request.
    ///   - endpoints: The URLs for this run.
    ///   - session: The session that owns the task.
    ///   - payload: The upload body; ignored for downloads.
    /// - Returns: A task that hasn't started yet.
    private static func makeTask(
        _ direction: Direction,
        endpoints: Endpoints,
        session: URLSession,
        payload: Data
    ) -> URLSessionTask {
        switch direction {
        case .download:
            return session.dataTask(with: URLRequest(url: endpoints.download))
        case .upload:
            var request = URLRequest(url: endpoints.upload)
            request.httpMethod = "POST"
            request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            return session.uploadTask(with: request, from: payload)
        }
    }
}

// Converting a `Duration` to a plain number takes a few steps, so these
// helpers live in an extension on the standard type.
extension Duration {
    /// The duration in seconds, as a `Double`.
    var seconds: Double {
        // `components` splits a duration into whole seconds plus attoseconds (10⁻¹⁸ s).
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }

    /// The duration in milliseconds, as a `Double`.
    var milliseconds: Double {
        seconds * 1000
    }
}
