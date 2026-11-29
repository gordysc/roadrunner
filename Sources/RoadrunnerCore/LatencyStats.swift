/// A summary of round-trip time samples.
public struct LatencyStats: Codable, Hashable, Sendable {
    /// The fastest sample, in milliseconds.
    public let minimum: Double
    /// The middle sample, in milliseconds. This is the "ping" Roadrunner shows.
    public let median: Double
    /// The mean change between back-to-back samples, in milliseconds.
    ///
    /// This is how most speed tests define jitter. It measures how much the
    /// delay wobbles, which matters more for calls and games than the delay itself.
    public let jitter: Double
    /// How many samples went into the summary.
    public let count: Int

    /// Summarises samples in the order they were taken.
    ///
    /// The order matters for jitter, which compares neighbours.
    ///
    /// - Parameter samples: Round-trip times in milliseconds.
    /// - Returns: `nil` if `samples` is empty. `init?` is a *failable*
    ///   initialiser: it can return `nil` instead of a value.
    public init?(samples: [Double]) {
        guard !samples.isEmpty else { return nil }
        let sorted = samples.sorted()
        let middle = sorted.count / 2
        median = sorted.count.isMultiple(of: 2)
            ? (sorted[middle - 1] + sorted[middle]) / 2
            : sorted[middle]
        minimum = sorted[0]
        count = samples.count

        if samples.count < 2 {
            jitter = 0
        } else {
            // `zip` pairs each sample with the next one: (s0, s1), (s1, s2), …
            let changes = zip(samples, samples.dropFirst()).map { abs($1 - $0) }
            jitter = changes.reduce(0, +) / Double(changes.count)
        }
    }
}
