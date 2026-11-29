import RoadrunnerCore
import SwiftUI

/// The Settings window (Roadrunner › Settings…, ⌘,).
struct SettingsView: View {
    /// The shared model, to disable changes mid-test.
    let model: SpeedTestModel

    /// Seconds per transfer.
    ///
    /// `@AppStorage` is a property wrapper that reads and writes a
    /// `UserDefaults` key, and redraws the view when it changes. The engine
    /// reads the same key when a test starts.
    @AppStorage(Preferences.durationKey) private var duration = Preferences.defaultDuration

    /// Parallel streams per transfer.
    @AppStorage(Preferences.streamsKey) private var streams = Preferences.defaultStreams

    /// Which servers to test against.
    ///
    /// `@AppStorage` can store an enum directly when its raw value is a
    /// `String` or `Int`; it saves the raw value.
    @AppStorage(Preferences.providerKey) private var provider: SpeedTestProvider = .apple

    /// Whether a test starts when the app opens.
    @AppStorage(Preferences.runOnLaunchKey) private var runOnLaunch = false

    /// The settings form.
    var body: some View {
        Form {
            Section {
                Picker("Server", selection: $provider) {
                    ForEach(SpeedTestProvider.allCases, id: \.self) { provider in
                        Text(provider.title).tag(provider)
                    }
                }
                .pickerStyle(.segmented)
                Text(providerNote)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Picker("Test length", selection: $duration) {
                    ForEach(Preferences.durationChoices, id: \.self) { seconds in
                        Text("\(seconds) s").tag(seconds)
                    }
                }
                .pickerStyle(.segmented)
                Text("How long each of the download and upload tests runs. Longer tests are steadier.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Stepper("Parallel streams: \(streams)", value: $streams, in: 1...16)
                Text("More streams fill fast links better. Use 1 to see what a single download gets.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Run a test when Roadrunner opens", isOn: $runOnLaunch)
            }

            Section {
                Button("Restore Defaults") {
                    provider = .apple
                    duration = Preferences.defaultDuration
                    streams = Preferences.defaultStreams
                    runOnLaunch = false
                }
            }
        }
        .formStyle(.grouped)
        .disabled(model.isRunning)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// A line about the selected server.
    private var providerNote: String {
        switch provider {
        case .apple:
            "Apple's CDN, the same servers as the networkQuality command. Best for fast connections."
        case .cloudflare:
            "speed.cloudflare.com. After a few tests on a fast connection, Cloudflare can slow or block downloads for a while."
        }
    }
}
