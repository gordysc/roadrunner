/// A playful tier for a download speed, shown under the result.
public enum SpeedRating: String, CaseIterable, Sendable {
    /// Under 25 Mbps.
    case tortoise
    /// 25 to 100 Mbps.
    case jackrabbit
    /// 100 to 300 Mbps.
    case pronghorn
    /// 300 Mbps and up.
    case roadrunner

    /// The tier for a download speed.
    ///
    /// - Parameter mbps: A download speed in Mbps.
    public init(mbps: Double) {
        switch mbps {
        case ..<25: self = .tortoise
        case ..<100: self = .jackrabbit
        case ..<300: self = .pronghorn
        default: self = .roadrunner
        }
    }

    /// The tier's name, such as `"Jackrabbit"`.
    public var title: String {
        rawValue.prefix(1).uppercased() + rawValue.dropFirst()
    }

    /// A one-line description of the tier.
    public var tagline: String {
        switch self {
        case .tortoise: "Slow and steady. Fine for email and music."
        case .jackrabbit: "Quick on its feet. HD streaming and calls are easy."
        case .pronghorn: "Built for distance. 4K streams and big downloads."
        case .roadrunner: "Leaves the rest in the dust."
        }
    }
}
