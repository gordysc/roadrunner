import Foundation

/// Which way data flows in a transfer test.
public enum Direction: String, Codable, CaseIterable, Sendable {
    /// From the server to this Mac.
    case download
    /// From this Mac to the server.
    case upload
}

/// The outcome of one download or upload test.
public struct TransferSummary: Codable, Hashable, Sendable {
    /// The steady-state speed, in Mbps.
    public let mbps: Double
    /// Bytes moved, warm-up included.
    public let bytes: Int64
    /// Pings taken while the transfer ran, or `nil` if none came back.
    ///
    /// Compare this with the idle ping. A big jump means the router queues
    /// too much data when the link is busy ("bufferbloat"), which makes calls
    /// stutter while someone downloads.
    public let loadedLatency: LatencyStats?

    /// Makes a summary.
    ///
    /// - Parameters:
    ///   - mbps: The steady-state speed, in Mbps.
    ///   - bytes: Bytes moved, warm-up included.
    ///   - loadedLatency: Pings taken during the transfer, if any.
    public init(mbps: Double, bytes: Int64, loadedLatency: LatencyStats?) {
        self.mbps = mbps
        self.bytes = bytes
        self.loadedLatency = loadedLatency
    }
}

/// One finished speed test, as saved in the history.
public struct SpeedTestResult: Codable, Hashable, Identifiable, Sendable {
    /// A unique id, for lists and deletes.
    public let id: UUID
    /// When the test finished.
    public let date: Date
    /// The idle ping and jitter.
    public let idleLatency: LatencyStats
    /// The download test.
    public let download: TransferSummary
    /// The upload test.
    public let upload: TransferSummary
    /// The data centre that answered, if the trace request worked.
    public let server: ServerInfo?
    /// How the Mac was connected, such as `"Wi-Fi"`. The app fills this in.
    public var network: String?

    /// Makes a result.
    ///
    /// Swift would write a *memberwise* initialiser for a struct by itself,
    /// but only `internal` ones. Another module (the app) needs a `public`
    /// one, so it's spelled out here, with defaults for `id` and `date`.
    ///
    /// - Parameters:
    ///   - id: A unique id. Defaults to a new random one.
    ///   - date: When the test finished. Defaults to now.
    ///   - idleLatency: The ping before any transfer.
    ///   - download: The download test.
    ///   - upload: The upload test.
    ///   - server: The data centre that answered, if known.
    ///   - network: How the Mac was connected, if known.
    public init(
        id: UUID = UUID(),
        date: Date = Date(),
        idleLatency: LatencyStats,
        download: TransferSummary,
        upload: TransferSummary,
        server: ServerInfo?,
        network: String? = nil
    ) {
        self.id = id
        self.date = date
        self.idleLatency = idleLatency
        self.download = download
        self.upload = upload
        self.server = server
        self.network = network
    }

    /// A plain-text summary for the clipboard.
    public var summary: String {
        var lines = [
            "Roadrunner speed test",
            "Download: \(SpeedText.format(mbps: download.mbps))",
            "Upload: \(SpeedText.format(mbps: upload.mbps))",
            "Ping: \(SpeedText.latency(ms: idleLatency.median)) (jitter \(SpeedText.latency(ms: idleLatency.jitter)))",
        ]
        if let loaded = download.loadedLatency {
            lines.append("Ping while downloading: \(SpeedText.latency(ms: loaded.median))")
        }
        if let loaded = upload.loadedLatency {
            lines.append("Ping while uploading: \(SpeedText.latency(ms: loaded.median))")
        }
        if let server { lines.append("Server: \(server.displayName)") }
        if let network { lines.append("Network: \(network)") }
        lines.append("Date: \(date.formatted(date: .abbreviated, time: .shortened))")
        return lines.joined(separator: "\n")
    }
}

// An *extension* adds members to an existing type, here the standard `Array`.
// The `where` clause limits it to arrays of results, so `[Int]` gets no `csv`.
extension Array where Element == SpeedTestResult {
    /// The results as CSV, one row per test, with a header row.
    ///
    /// Dates are ISO 8601 in UTC, so spreadsheets in any time zone sort them right.
    public var csv: String {
        let header = "date,download_mbps,upload_mbps,ping_ms,jitter_ms,download_loaded_ping_ms,upload_loaded_ping_ms,server,network"
        let formatter = ISO8601DateFormatter()
        let rows = map { result in
            [
                formatter.string(from: result.date),
                String(format: "%.2f", result.download.mbps),
                String(format: "%.2f", result.upload.mbps),
                String(format: "%.1f", result.idleLatency.median),
                String(format: "%.1f", result.idleLatency.jitter),
                result.download.loadedLatency.map { String(format: "%.1f", $0.median) } ?? "",
                result.upload.loadedLatency.map { String(format: "%.1f", $0.median) } ?? "",
                result.server?.colo ?? "",
                result.network ?? "",
            ].joined(separator: ",")
        }
        return ([header] + rows).joined(separator: "\n") + "\n"
    }
}
