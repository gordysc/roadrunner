import Foundation

/// Turns a running byte count into speeds.
///
/// The engine reads the total bytes moved every 100 ms and records it here.
/// The meter then answers two questions: how fast is it going *right now*
/// (for the live gauge), and how fast was it overall (for the result).
public struct ThroughputMeter: Sendable {
    /// One reading: the total bytes moved since the transfer started.
    public struct Point: Hashable, Sendable {
        /// Seconds since the transfer started.
        public let elapsed: TimeInterval
        /// Bytes moved so far.
        public let totalBytes: Int64
    }

    /// Seconds at the start to leave out of the final result.
    ///
    /// TCP starts slowly and ramps up ("slow start"), so the first second or
    /// two under-reads the link. Skipping them gives a fairer steady-state number.
    public let warmup: TimeInterval

    /// Every reading so far, oldest first.
    public private(set) var points: [Point] = []

    /// Makes an empty meter.
    ///
    /// - Parameter warmup: Seconds to leave out of ``steadyMbps``.
    public init(warmup: TimeInterval) {
        self.warmup = warmup
    }

    /// Adds a reading.
    ///
    /// - Parameters:
    ///   - elapsed: Seconds since the transfer started. Must not go backwards.
    ///   - totalBytes: Bytes moved so far.
    public mutating func record(elapsed: TimeInterval, totalBytes: Int64) {
        points.append(Point(elapsed: elapsed, totalBytes: totalBytes))
    }

    /// The speed over the last `window` seconds, for the live gauge.
    ///
    /// - Parameter window: How far back to look. Shorter is twitchier.
    /// - Returns: Mbps, or 0 with fewer than two readings.
    public func rollingMbps(window: TimeInterval = 1) -> Double {
        guard let last = points.last, let first = points.first else { return 0 }
        // The newest reading at least `window` old, or the oldest if none is.
        let start = points.last { $0.elapsed <= last.elapsed - window } ?? first
        return megabitsPerSecond(
            bytes: last.totalBytes - start.totalBytes,
            seconds: last.elapsed - start.elapsed
        )
    }

    /// The average speed after the warm-up, or `nil` if the transfer ended
    /// before any reading past the warm-up.
    public var steadyMbps: Double? {
        guard let last = points.last,
              let start = points.first(where: { $0.elapsed >= warmup }),
              last.elapsed > start.elapsed
        else { return nil }
        return megabitsPerSecond(
            bytes: last.totalBytes - start.totalBytes,
            seconds: last.elapsed - start.elapsed
        )
    }

    /// The average speed over the whole transfer, warm-up included.
    public var overallMbps: Double {
        guard let last = points.last else { return 0 }
        return megabitsPerSecond(bytes: last.totalBytes, seconds: last.elapsed)
    }

    /// The number to report: ``steadyMbps`` when there is one, else ``overallMbps``.
    public var resultMbps: Double {
        steadyMbps ?? overallMbps
    }

    /// Bytes moved so far.
    public var totalBytes: Int64 {
        points.last?.totalBytes ?? 0
    }
}
