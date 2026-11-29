/// Maps a speed onto the gauge's arc.
///
/// A linear 0–1000 Mbps dial would leave a 20 Mbps connection barely off the
/// peg. Instead the tick marks are evenly spaced, and the needle moves
/// linearly *between* neighbouring ticks, like most speed test dials.
public enum GaugeScale {
    /// The labelled marks on the dial, in Mbps.
    public static let ticks: [Double] = [0, 5, 10, 25, 50, 100, 250, 500, 1000]

    /// The number of gaps between ticks.
    private static var segments: Double { Double(ticks.count - 1) }

    /// How far round the dial a speed sits.
    ///
    /// - Parameter mbps: A speed in Mbps.
    /// - Returns: 0 at the first tick, 1 at the last. Speeds past the last tick stay at 1.
    public static func fraction(forMbps mbps: Double) -> Double {
        guard mbps > 0 else { return 0 }
        // `where` filters the loop: only gaps whose top tick is above `mbps`.
        // The first one is the gap the speed falls in.
        for index in 1..<ticks.count where mbps <= ticks[index] {
            let low = ticks[index - 1]
            let high = ticks[index]
            let withinGap = (mbps - low) / (high - low)
            return (Double(index - 1) + withinGap) / segments
        }
        return 1
    }

    /// Where a tick mark sits on the dial.
    ///
    /// - Parameter index: The tick's position in ``ticks``.
    /// - Returns: A fraction from 0 to 1.
    public static func fraction(ofTick index: Int) -> Double {
        Double(index) / segments
    }

    /// A short label for a tick, such as `"250"` or `"1G"`.
    ///
    /// - Parameter mbps: A tick value from ``ticks``.
    public static func label(forTick mbps: Double) -> String {
        mbps >= 1000 ? "\(Int(mbps / 1000))G" : "\(Int(mbps))"
    }
}
