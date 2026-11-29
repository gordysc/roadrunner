import Foundation
import Testing
// `@testable` also exposes `internal` declarations to the tests, not just `public` ones.
@testable import RoadrunnerCore

// These tests use Swift Testing (`import Testing`). `@Suite` groups tests,
// `@Test` marks one, and `#expect` checks a condition and reports the actual
// values when it fails.

/// Checks how speeds and latencies turn into text.
@Suite struct SpeedTextTests {
    /// Precision drops as the number grows, and 1000 Mbps switches to Gbps.
    @Test(arguments: [
        (0.854, "0.85", "Mbps"),
        (54.33, "54.3", "Mbps"),
        (543.4, "543", "Mbps"),
        (1234, "1.23", "Gbps"),
        (-3, "0.00", "Mbps"),
    ])
    func parts(mbps: Double, value: String, unit: String) {
        let parts = SpeedText.parts(mbps: mbps)
        #expect(parts.value == value)
        #expect(parts.unit == unit)
    }

    /// Axis labels are short, with no unit.
    @Test func compact() {
        #expect(SpeedText.compact(mbps: 0) == "0")
        #expect(SpeedText.compact(mbps: 750) == "750")
        #expect(SpeedText.compact(mbps: 2.5) == "2.5")
        #expect(SpeedText.compact(mbps: 1000) == "1G")
        #expect(SpeedText.compact(mbps: 1500) == "1.5G")
    }

    /// Latencies under 10 ms keep a decimal.
    @Test func latency() {
        #expect(SpeedText.latency(ms: 2.94) == "2.9 ms")
        #expect(SpeedText.latency(ms: 23.4) == "23 ms")
    }

    /// 12.5 MB in one second is 100 Mbps; zero time gives zero, not infinity.
    @Test func bytesToMegabits() {
        #expect(megabitsPerSecond(bytes: 12_500_000, seconds: 1) == 100)
        #expect(megabitsPerSecond(bytes: 1, seconds: 0) == 0)
    }
}

/// Checks where speeds land on the dial.
@Suite struct GaugeScaleTests {
    /// Ticks are evenly spaced, and speeds between them interpolate.
    @Test func fractions() {
        #expect(GaugeScale.fraction(forMbps: 0) == 0)
        #expect(GaugeScale.fraction(forMbps: 1000) == 1)
        #expect(GaugeScale.fraction(forMbps: 5000) == 1)
        // 100 Mbps is tick 5 of 8.
        #expect(GaugeScale.fraction(forMbps: 100) == 5.0 / 8.0)
        // 75 is halfway between the 50 and 100 ticks (4 and 5).
        #expect(GaugeScale.fraction(forMbps: 75) == 4.5 / 8.0)
    }

    /// Labels are whole numbers, with gigabits as "G".
    @Test func labels() {
        #expect(GaugeScale.label(forTick: 250) == "250")
        #expect(GaugeScale.label(forTick: 1000) == "1G")
    }
}

/// Checks latency summaries.
@Suite struct LatencyStatsTests {
    /// No samples means no summary.
    @Test func emptyIsNil() {
        #expect(LatencyStats(samples: []) == nil)
    }

    /// Median sorts; jitter compares neighbours in the original order.
    @Test func medianAndJitter() throws {
        // `try #require` fails the test (instead of crashing) if the value is
        // nil, and unwraps it otherwise.
        let stats = try #require(LatencyStats(samples: [10, 30, 20, 40]))
        #expect(stats.minimum == 10)
        #expect(stats.median == 25)
        // |30-10| + |20-30| + |40-20| = 50, over 3 pairs.
        #expect(abs(stats.jitter - 50.0 / 3.0) < 1e-9)
        #expect(stats.count == 4)
    }

    /// One sample has no neighbour, so no jitter.
    @Test func singleSample() throws {
        let stats = try #require(LatencyStats(samples: [12]))
        #expect(stats.median == 12)
        #expect(stats.jitter == 0)
    }
}

/// Checks the throughput meter.
@Suite struct ThroughputMeterTests {
    /// Builds a meter fed with `bytesPerTick` every 0.5 s for `ticks` ticks.
    ///
    /// - Parameters:
    ///   - rates: Bytes per second during each tick, in order.
    ///   - warmup: The meter's warm-up.
    /// - Returns: The filled meter.
    private func meter(rates: [Int64], warmup: TimeInterval = 1) -> ThroughputMeter {
        var meter = ThroughputMeter(warmup: warmup)
        var total: Int64 = 0
        for (index, rate) in rates.enumerated() {
            total += rate / 2
            meter.record(elapsed: Double(index + 1) * 0.5, totalBytes: total)
        }
        return meter
    }

    /// The warm-up is left out of the steady speed.
    @Test func steadyIgnoresWarmup() throws {
        // A slow first second, then a steady 12.5 MB/s (100 Mbps).
        let meter = meter(rates: [1_000_000, 1_000_000, 12_500_000, 12_500_000, 12_500_000, 12_500_000])
        let steady = try #require(meter.steadyMbps)
        #expect(abs(steady - 100) < 1e-9)
        #expect(meter.overallMbps < steady)
        #expect(meter.resultMbps == steady)
    }

    /// The rolling speed only looks at the last window.
    @Test func rollingUsesWindow() {
        let meter = meter(rates: [1_000_000, 1_000_000, 1_000_000, 12_500_000, 12_500_000])
        #expect(abs(meter.rollingMbps(window: 1) - 100) < 1e-9)
    }

    /// A transfer shorter than the warm-up falls back to the overall average.
    @Test func shortTransferFallsBack() {
        let meter = meter(rates: [12_500_000], warmup: 2)
        #expect(meter.steadyMbps == nil)
        #expect(abs(meter.resultMbps - 100) < 1e-9)
    }

    /// An empty meter reads zero rather than crashing.
    @Test func emptyMeter() {
        let meter = ThroughputMeter(warmup: 1)
        #expect(meter.rollingMbps() == 0)
        #expect(meter.resultMbps == 0)
    }
}

/// Checks server parsing.
@Suite struct ServerInfoTests {
    /// The trace body gives the colo and HTTP version, and the IP is dropped.
    @Test func parsesTrace() throws {
        let trace = "fl=1408f110\nh=speed.cloudflare.com\nip=203.0.113.7\nhttp=http/2\ncolo=DFW\n"
        let server = try #require(ServerInfo(trace: trace))
        #expect(server.colo == "DFW")
        #expect(server.httpVersion == "http/2")
        #expect(server.provider == .cloudflare)
        #expect(server.displayName == "Cloudflare · Dallas")
    }

    /// A body with no colo isn't a server.
    @Test func missingColo() {
        #expect(ServerInfo(trace: "h=example.com\n") == nil)
    }

    /// Unknown codes show the code instead of a city.
    @Test func unknownColo() {
        #expect(ServerInfo(colo: "ZZZ").displayName == "Cloudflare · ZZZ")
    }

    /// Apple edge names give the site, and its metro gives the city.
    @Test func appleEndpoint() throws {
        let server = try #require(ServerInfo(appleEndpoint: "usdal2-edge-fx-011.aaplimg.com"))
        #expect(server.colo == "usdal2")
        #expect(server.provider == .apple)
        #expect(server.displayName == "Apple · Dallas")
    }

    /// History saved before the `provider` field existed still loads, as Cloudflare.
    @Test func decodesOldHistory() throws {
        let json = Data(#"{"colo":"DFW","httpVersion":"http/2"}"#.utf8)
        let server = try JSONDecoder().decode(ServerInfo.self, from: json)
        #expect(server.provider == nil)
        #expect(server.displayName == "Cloudflare · Dallas")
    }

    /// Apple's config JSON maps onto the three URLs and the server.
    @Test func appleConfig() throws {
        let json = Data("""
        {"version": 1, "test_endpoint": "usdal2-edge-fx-011.aaplimg.com",
         "urls": {"small_https_download_url": "https://example.com/small",
                  "large_https_download_url": "https://example.com/large",
                  "https_upload_url": "https://example.com/slurp",
                  "small_download_url": "https://example.com/small"}}
        """.utf8)
        let endpoints = try Endpoints.apple(config: json)
        #expect(endpoints.ping.lastPathComponent == "small")
        #expect(endpoints.download.lastPathComponent == "large")
        #expect(endpoints.upload.lastPathComponent == "slurp")
        #expect(endpoints.requestsPerStream == 1)
        #expect(endpoints.server?.displayName == "Apple · Dallas")
    }

    /// Cloudflare's URLs carry the byte count as a query.
    @Test func cloudflareEndpoints() {
        let endpoints = Endpoints.cloudflare(base: URL(string: "https://speed.example")!, downloadBytes: 9, server: nil)
        #expect(endpoints.ping.absoluteString == "https://speed.example/__down?bytes=0")
        #expect(endpoints.download.absoluteString == "https://speed.example/__down?bytes=9")
        #expect(endpoints.upload.absoluteString == "https://speed.example/__up")
    }

    /// Every `dur` is summed; entries without one (like `cfL4`) add nothing.
    @Test func serverTiming() {
        let header = #"cfSpeedEdge;dur=5, cfSpeedWorker;dur=16, cfL4;desc="?proto=TCP&rtt=23863""#
        #expect(ServerTiming.totalMilliseconds(header) == 21)
        #expect(ServerTiming.totalMilliseconds("") == 0)
    }
}

/// Checks error messages.
@Suite struct BadStatusTests {
    /// A rate limit gets advice; other codes get the code.
    @Test func messages() {
        #expect(BadStatus(code: 429).errorDescription?.contains("different server") == true)
        #expect(BadStatus(code: 503).errorDescription == "The test server replied with HTTP 503.")
    }
}

/// Checks the speed tiers.
@Suite struct SpeedRatingTests {
    /// Each boundary belongs to the faster tier.
    @Test func tiers() {
        #expect(SpeedRating(mbps: 24.9) == .tortoise)
        #expect(SpeedRating(mbps: 25) == .jackrabbit)
        #expect(SpeedRating(mbps: 100) == .pronghorn)
        #expect(SpeedRating(mbps: 300) == .roadrunner)
        #expect(SpeedRating.roadrunner.title == "Roadrunner")
    }
}

/// Checks saving, loading and exporting results.
@Suite struct HistoryTests {
    /// Makes a result with the given speeds.
    ///
    /// - Parameters:
    ///   - down: Download Mbps.
    ///   - date: When it ran.
    /// - Returns: A result with fixed latency and upload.
    private func result(down: Double, date: Date) -> SpeedTestResult {
        SpeedTestResult(
            date: date,
            idleLatency: LatencyStats(samples: [20, 22])!,
            download: TransferSummary(mbps: down, bytes: 1, loadedLatency: LatencyStats(samples: [80])),
            upload: TransferSummary(mbps: 20, bytes: 1, loadedLatency: nil),
            server: ServerInfo(colo: "DFW"),
            network: "Wi-Fi"
        )
    }

    /// A missing file loads as empty, and a save loads back newest first.
    @Test func roundTrip() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = HistoryStore(fileURL: folder.appending(path: "history.json"))

        #expect(try store.load().isEmpty)

        let old = result(down: 50, date: Date(timeIntervalSince1970: 1_000))
        let new = result(down: 90, date: Date(timeIntervalSince1970: 2_000))
        try store.save([old, new])
        #expect(try store.load() == [new, old])
    }

    /// CSV has a header and one row per result; missing values are blank.
    @Test func csv() {
        let rows = [result(down: 123.456, date: Date(timeIntervalSince1970: 0))].csv
            .split(separator: "\n")
        #expect(rows.count == 2)
        #expect(rows[1] == "1970-01-01T00:00:00Z,123.46,20.00,21.0,2.0,80.0,,DFW,Wi-Fi")
    }
}

/// Runs a real, short test against Cloudflare.
///
/// Off by default, so `swift test` works offline. To run it:
/// `ROADRUNNER_NETWORK_TESTS=1 swift test --filter LiveSpeedTest`
@Suite(.enabled(if: ProcessInfo.processInfo.environment["ROADRUNNER_NETWORK_TESTS"] != nil))
struct LiveSpeedTest {
    /// An 8-second run finishes with plausible numbers and events in order.
    @Test func shortRun() async throws {
        var config = SpeedTestConfiguration()
        config.transferDuration = 8
        config.warmup = 2
        config.latencySamples = 5

        var phases: [SpeedTestPhase] = []
        var liveReadings = 0
        var result: SpeedTestResult?
        for try await event in SpeedTest(configuration: config).run() {
            switch event {
            case .phase(let phase): phases.append(phase)
            case .throughput: liveReadings += 1
            case .finished(let finished): result = finished
            default: break
            }
        }

        let finished = try #require(result)
        print("LIVE:", finished.summary.replacingOccurrences(of: "\n", with: " | "))
        #expect(phases == [.connecting, .latency, .download, .upload])
        #expect(liveReadings > 100)
        #expect(finished.download.mbps > 0)
        #expect(finished.upload.mbps > 0)
        #expect(finished.idleLatency.median > 0)
    }
}
