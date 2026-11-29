import Foundation
import RoadrunnerCore

/// The `UserDefaults` keys for Roadrunner's settings, and their defaults.
///
/// An `enum` with no cases is a common Swift namespace: it can hold static
/// members but can never be created by accident.
enum Preferences {
    /// Seconds each of the download and upload tests runs.
    static let durationKey = "transferSeconds"
    /// Parallel streams per transfer.
    static let streamsKey = "streams"
    /// Which servers to test against: a ``SpeedTestProvider`` raw value.
    static let providerKey = "server"
    /// Whether to start a test as soon as the app opens.
    ///
    /// Because `UserDefaults` also reads launch arguments, this can be turned
    /// on for one launch only: `open -a Roadrunner --args -runOnLaunch YES`.
    static let runOnLaunchKey = "runOnLaunch"

    /// The choices offered for ``durationKey``.
    static let durationChoices = [5, 10, 20]
    /// The default for ``durationKey``.
    static let defaultDuration = 10
    /// The default for ``streamsKey``.
    static let defaultStreams = 6

    /// Builds the engine configuration from the saved settings.
    ///
    /// - Parameter defaults: Where the settings live.
    /// - Returns: A configuration with the user's duration and stream count.
    static func configuration(from defaults: UserDefaults = .standard) -> SpeedTestConfiguration {
        var config = SpeedTestConfiguration()
        // `integer(forKey:)` returns 0 for a key that was never set, so treat
        // 0 as "use the default".
        let seconds = defaults.integer(forKey: durationKey)
        let streams = defaults.integer(forKey: streamsKey)
        config.transferDuration = TimeInterval(seconds > 0 ? seconds : defaultDuration)
        config.streams = streams > 0 ? streams : defaultStreams
        // `SpeedTestProvider(rawValue:)` is failable: an unknown or missing
        // string gives `nil`, and `??` falls back to Apple.
        config.provider = defaults.string(forKey: providerKey).flatMap(SpeedTestProvider.init(rawValue:)) ?? .apple
        // Short tests get a shorter warm-up so there's still data left to measure.
        config.warmup = min(2, config.transferDuration / 4)
        return config
    }
}
