import Foundation

/// Turns a speed in megabits per second into display text.
///
/// Speed tests report *bits*, not bytes: 100 Mbps is 12.5 MB/s. Every speed in
/// Roadrunner is in Mbps (10⁶ bits per second) until it reaches the screen.
public enum SpeedText {
    /// Splits a speed into a number and a unit, such as `("543", "Mbps")`.
    ///
    /// Precision drops as the number grows, so the text stays about four
    /// characters wide: `0.85`, `54.3`, `543`, then `1.23 Gbps`.
    ///
    /// - Parameter mbps: A speed in megabits per second. Negative is treated as zero.
    /// - Returns: The number and its unit, separately, so a view can style them apart.
    public static func parts(mbps: Double) -> (value: String, unit: String) {
        let mbps = max(mbps, 0)
        switch mbps {
        case ..<10:
            return (String(format: "%.2f", mbps), "Mbps")
        case ..<100:
            return (String(format: "%.1f", mbps), "Mbps")
        case ..<1000:
            return (String(format: "%.0f", mbps), "Mbps")
        default:
            return (String(format: "%.2f", mbps / 1000), "Gbps")
        }
    }

    /// A speed as one string, such as `"54.3 Mbps"`.
    ///
    /// - Parameter mbps: A speed in megabits per second.
    public static func format(mbps: Double) -> String {
        let (value, unit) = parts(mbps: mbps)
        return "\(value) \(unit)"
    }

    /// A short speed for chart axes, such as `"500"` or `"1.5G"`.
    ///
    /// The unit is left off: the chart's title says Mbps. Gigabits get a `G`.
    ///
    /// - Parameter mbps: A speed in megabits per second.
    public static func compact(mbps: Double) -> String {
        if mbps >= 1000 {
            let gbps = mbps / 1000
            // Whole numbers drop the ".0": "1G", not "1.0G".
            return gbps == gbps.rounded() ? "\(Int(gbps))G" : String(format: "%.1fG", gbps)
        }
        return mbps == mbps.rounded() ? "\(Int(mbps))" : String(format: "%.1f", mbps)
    }

    /// A latency as a whole number of milliseconds, such as `"23 ms"`.
    ///
    /// Values under 10 ms keep one decimal, since a 2 ms ping and a 2.9 ms
    /// ping are a real difference on a LAN.
    ///
    /// - Parameter ms: A duration in milliseconds.
    public static func latency(ms: Double) -> String {
        let ms = max(ms, 0)
        return ms < 10 ? String(format: "%.1f ms", ms) : String(format: "%.0f ms", ms)
    }
}

/// Converts bytes moved over a span of time into megabits per second.
///
/// - Parameters:
///   - bytes: Bytes transferred.
///   - seconds: How long the transfer took.
/// - Returns: The speed in Mbps, or 0 when `seconds` isn't positive.
public func megabitsPerSecond(bytes: Int64, seconds: TimeInterval) -> Double {
    guard seconds > 0 else { return 0 }
    return Double(bytes) * 8 / 1_000_000 / seconds
}
