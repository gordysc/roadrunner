import RoadrunnerCore
import SwiftUI

/// The two screens in the main window.
enum Screen: String, CaseIterable, Identifiable {
    /// The speed test.
    case test = "Test"
    /// Past results.
    case history = "History"

    /// Identity for `ForEach`; the raw value is unique.
    var id: String { rawValue }
}

/// The main window: the sky background, the header, and the current screen.
struct ContentView: View {
    /// The shared model.
    let model: SpeedTestModel

    /// Which screen is showing. `@State` keeps it across redraws.
    @State private var screen: Screen = .test

    /// The window's content.
    var body: some View {
        VStack(spacing: 18) {
            Header(model: model, screen: $screen)
            // `switch` picks the screen. Both stay in the same spot, so
            // switching swaps one for the other.
            switch screen {
            case .test: TestView(model: model)
            case .history: HistoryView(model: model)
            }
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 24)
        .padding(.top, 8)
        .frame(minWidth: 820, minHeight: 720)
        .background {
            DesertSky(
                intensity: model.isRunning ? GaugeScale.fraction(forMbps: model.gaugeMbps) : 0,
                tint: model.gaugeDirection.map(Theme.color(for:)) ?? .white
            )
        }
        // The design is built for a dark sky, so pin dark mode for this window
        // whatever the system setting is.
        .preferredColorScheme(.dark)
        // `.onAppear` runs when the window's content first shows.
        .onAppear { model.startIfRunOnLaunch() }
        .onChange(of: model.isRunning) { _, running in
            // Starting a test from History (⌘R) jumps to the test screen.
            if running { screen = .test }
        }
    }
}

/// The top row: wordmark, screen picker, and connection badges.
private struct Header: View {
    /// The shared model.
    let model: SpeedTestModel
    /// The selected screen.
    ///
    /// `@Binding` is a read/write reference to state owned by the parent
    /// view, so the picker here can change `ContentView`'s `screen`.
    @Binding var screen: Screen

    /// The header row.
    var body: some View {
        // Three equal-width columns keep the picker centred whatever the
        // wordmark and badges measure.
        HStack {
            Wordmark()
                .frame(maxWidth: .infinity, alignment: .leading)

            Picker("Screen", selection: $screen) {
                ForEach(Screen.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 200)

            HStack(spacing: 8) {
                Badge(text: model.network.kind.label, symbol: model.network.kind.symbol,
                      tint: model.network.kind == .offline ? Theme.uploadDeep : .white)
                // `if let` shows the server badge only once the server is known.
                if let server = model.server ?? model.latestResult?.server ?? model.history.first?.server {
                    Badge(text: server.displayName, symbol: "server.rack", tint: .white)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}

/// "ROADRUNNER" in slanted, tracked type with a bird and speed streaks.
private struct Wordmark: View {
    /// The wordmark.
    var body: some View {
        HStack(spacing: 8) {
            // Three short bars trailing the bird, like motion lines.
            VStack(alignment: .trailing, spacing: 3) {
                Capsule().frame(width: 14, height: 2)
                Capsule().frame(width: 22, height: 2)
                Capsule().frame(width: 10, height: 2)
            }
            .foregroundStyle(Theme.ember.opacity(0.8))
            Image(systemName: "bird.fill")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(
                    LinearGradient(colors: [Theme.upload, Theme.ember], startPoint: .top, endPoint: .bottom)
                )
            Text("ROADRUNNER")
                .font(Theme.rounded(19, weight: .heavy))
                .italic()
                .tracking(3)
                .foregroundStyle(
                    LinearGradient(colors: [.white, .white.opacity(0.7)], startPoint: .top, endPoint: .bottom)
                )
        }
    }
}

/// A small rounded label, such as the Wi-Fi badge.
private struct Badge: View {
    /// The label text.
    let text: String
    /// The SF Symbol.
    let symbol: String
    /// The text colour.
    let tint: Color

    /// The badge.
    var body: some View {
        Label(text, systemImage: symbol)
            .font(Theme.rounded(12, weight: .medium))
            .foregroundStyle(tint.opacity(0.85))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .glassPanel(cornerRadius: 20)
    }
}
