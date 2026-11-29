import AppKit
import RoadrunnerCore
import SwiftUI

/// The main screen: the dial, the step tracker, the result cards and the live chart.
struct TestView: View {
    /// The shared model.
    let model: SpeedTestModel

    /// The screen's layout, top to bottom.
    var body: some View {
        VStack(spacing: 18) {
            // `alignment: .bottom` puts the action row in the open gap at the
            // bottom of the dial. The readout fills the whole frame, so it stays centred.
            ZStack(alignment: .bottom) {
                GaugeView(mbps: model.gaugeMbps, direction: model.gaugeDirection)
                GaugeCenter(model: model)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                GaugeActions(model: model)
                    .padding(.bottom, 6)
            }
            .frame(minHeight: 300, maxHeight: 400)

            PhaseTrack(model: model)

            HStack(spacing: 12) {
                MetricCard(
                    title: "Download",
                    symbol: "arrow.down.circle.fill",
                    tint: Theme.download,
                    value: model.displayedMbps(.download).map { SpeedText.parts(mbps: $0) },
                    detail: model.loadedMedian(.download).map { "Loaded ping \(SpeedText.latency(ms: $0))" },
                    isActive: model.phase == .download
                )
                MetricCard(
                    title: "Upload",
                    symbol: "arrow.up.circle.fill",
                    tint: Theme.upload,
                    value: model.displayedMbps(.upload).map { SpeedText.parts(mbps: $0) },
                    detail: model.loadedMedian(.upload).map { "Loaded ping \(SpeedText.latency(ms: $0))" },
                    isActive: model.phase == .upload
                )
                MetricCard(
                    title: "Ping",
                    symbol: "timer",
                    tint: Theme.latency,
                    value: model.displayedPing.map { latencyParts($0) },
                    detail: model.idleLatency.map { "Best \(SpeedText.latency(ms: $0.minimum))" },
                    isActive: model.phase == .latency
                )
                MetricCard(
                    title: "Jitter",
                    symbol: "waveform.path",
                    tint: Theme.jitter,
                    value: model.displayedJitter.map { latencyParts($0) },
                    detail: model.idleLatency.map { "\($0.count) samples" },
                    isActive: model.phase == .latency
                )
            }

            LiveChart(samples: model.samples, duration: model.transferDuration)
                .frame(height: 140)
        }
    }

    /// Splits `"23 ms"` into `("23", "ms")` for a card.
    ///
    /// - Parameter ms: Milliseconds.
    private func latencyParts(_ ms: Double) -> (value: String, unit: String) {
        (String(SpeedText.latency(ms: ms).dropLast(3)), "ms")
    }
}

/// What sits in the middle of the dial: the GO button, the live number, or the result.
private struct GaugeCenter: View {
    /// The shared model.
    let model: SpeedTestModel

    /// One of three layouts, by status.
    var body: some View {
        // A `switch` inside a view body picks which views to show. SwiftUI
        // animates between them using each branch's `.transition`.
        Group {
            switch model.status {
            case .idle:
                GoButton { model.start() }
                    .transition(.scale.combined(with: .opacity))
            case .failed:
                // The message itself shows in `GaugeActions`, under the dial.
                GoButton { model.start() }
                    .transition(.scale.combined(with: .opacity))
            case .running:
                RunningReadout(model: model)
                    .transition(.opacity)
            case .finished:
                FinishedReadout(model: model)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.8), value: model.status)
    }
}

/// The big round start button, with a slow pulsing halo.
private struct GoButton: View {
    /// Runs when clicked.
    let action: () -> Void

    /// Whether the halo is at the big end of its pulse.
    @State private var pulsing = false
    /// Whether the pointer is over the button.
    @State private var hovering = false

    /// The button.
    var body: some View {
        Button(action: action) {
            Text("GO")
                .font(Theme.rounded(44, weight: .heavy))
                .tracking(2)
                .foregroundStyle(.white)
                .frame(width: 140, height: 140)
                .background {
                    Circle().fill(
                        LinearGradient(
                            colors: [Theme.download, Theme.downloadDeep, Theme.uploadDeep],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                }
                .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1.5))
                .background {
                    // The halo: a blurred ring that breathes in and out.
                    Circle()
                        .stroke(Theme.download.opacity(0.6), lineWidth: 6)
                        .blur(radius: 10)
                        .scaleEffect(pulsing ? 1.28 : 1.04)
                        .opacity(pulsing ? 0.0 : 0.9)
                }
                .shadow(color: Theme.downloadDeep.opacity(0.6), radius: 24)
                .scaleEffect(hovering ? 1.05 : 1)
                // Make the whole circle clickable, not only the text.
                .contentShape(Circle())
        }
        // `.plain` drops the default bezel so only our drawing shows.
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.spring(response: 0.3), value: hovering)
        .help("Run a speed test (⌘R)")
        .onAppear {
            // `repeatForever` keeps the animation going; `autoreverses: false`
            // restarts it from small each time, like a sonar ping.
            withAnimation(.easeOut(duration: 1.8).repeatForever(autoreverses: false)) {
                pulsing = true
            }
        }
    }
}

/// The live readout during a test: phase, number, unit and a Stop button.
private struct RunningReadout: View {
    /// The shared model.
    let model: SpeedTestModel

    /// The stacked readout.
    var body: some View {
        VStack(spacing: 6) {
            Label(phaseTitle, systemImage: phaseSymbol)
                .font(Theme.rounded(13, weight: .semibold))
                .textCase(.uppercase)
                .tracking(1.5)
                .foregroundStyle(phaseColor)

            Text(value.value)
                .font(Theme.rounded(64, weight: .bold))
                .monospacedDigit()
                // `.numericText` rolls each digit as it changes, like an odometer.
                .contentTransition(.numericText(value: model.gaugeMbps))
                .animation(.snappy, value: value.value)
                .foregroundStyle(.white)

            Text(value.unit)
                .font(Theme.rounded(17, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
        }
    }

    /// The number and unit: the live speed, or the latest ping during the latency phase.
    private var value: (value: String, unit: String) {
        switch model.phase {
        case .latency:
            // `pings.last` is an Optional; `map` runs only if there is one.
            model.pings.last.map { (String(format: "%.0f", $0), "ms") } ?? ("–", "ms")
        case .download, .upload:
            SpeedText.parts(mbps: model.gaugeMbps)
        default:
            ("–", "connecting")
        }
    }

    /// The phase's name.
    private var phaseTitle: String {
        switch model.phase {
        case .latency: "Ping"
        case .download: "Download"
        case .upload: "Upload"
        default: "Connecting"
        }
    }

    /// The phase's symbol.
    private var phaseSymbol: String {
        switch model.phase {
        case .latency: "timer"
        case .download: "arrow.down"
        case .upload: "arrow.up"
        default: "antenna.radiowaves.left.and.right"
        }
    }

    /// The phase's colour.
    private var phaseColor: Color {
        switch model.phase {
        case .latency: Theme.latency
        case .download: Theme.download
        case .upload: Theme.upload
        default: .white.opacity(0.6)
        }
    }
}

/// The readout after a test: the download speed, its rating, and actions.
private struct FinishedReadout: View {
    /// The shared model.
    let model: SpeedTestModel

    /// The stacked readout.
    var body: some View {
        // `if let` unwraps the Optional: the block only runs when there's a result.
        if let result = model.latestResult {
            let parts = SpeedText.parts(mbps: result.download.mbps)
            let rating = SpeedRating(mbps: result.download.mbps)
            VStack(spacing: 6) {
                Label("Download", systemImage: "arrow.down")
                    .font(Theme.rounded(13, weight: .semibold))
                    .textCase(.uppercase)
                    .tracking(1.5)
                    .foregroundStyle(Theme.download)

                Text(parts.value)
                    .font(Theme.rounded(64, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                Text(parts.unit)
                    .font(Theme.rounded(17, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))

                Label(rating.title, systemImage: rating.symbol)
                    .font(Theme.rounded(13, weight: .bold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Theme.ember.opacity(0.22), in: Capsule())
                    .overlay(Capsule().strokeBorder(Theme.ember.opacity(0.5)))
                    .foregroundStyle(Theme.ember)
                    .help(rating.tagline)
                    .padding(.top, 6)
            }
        }
    }
}

/// The row in the gap at the bottom of the dial: Stop while running, Again
/// and Copy when finished, or the error after a failure.
private struct GaugeActions: View {
    /// The shared model.
    let model: SpeedTestModel

    /// Whether "Copied" is showing on the copy button.
    @State private var copied = false

    /// The row for the current status.
    var body: some View {
        Group {
            switch model.status {
            case .idle:
                // `EmptyView` shows nothing, but a `switch` must cover every case.
                EmptyView()
            case .running:
                Button("Stop", systemImage: "stop.fill") { model.cancel() }
            case .finished:
                HStack(spacing: 8) {
                    Button("Again", systemImage: "arrow.clockwise") { model.start() }
                    // `if let` again: the Copy button needs a result to copy.
                    if let result = model.latestResult {
                        Button(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc") {
                            copy(result)
                        }
                    }
                }
            case .failed(let message):
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(Theme.upload)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    /// Puts the result's text summary on the clipboard.
    ///
    /// - Parameter result: The result to copy.
    private func copy(_ result: SpeedTestResult) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(result.summary, forType: .string)
        copied = true
        // Switch the label back after a moment. The `Task` runs on the main
        // actor, like the view, so it may set `@State`.
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            copied = false
        }
    }
}

// Adds an SF Symbol to the core's rating type. Symbols are a UI concern, so
// they live in the app, not in `RoadrunnerCore`.
extension SpeedRating {
    /// The SF Symbol for the tier.
    var symbol: String {
        switch self {
        case .tortoise: "tortoise.fill"
        case .jackrabbit: "hare.fill"
        case .pronghorn: "wind"
        case .roadrunner: "bird.fill"
        }
    }
}

/// Three steps (Ping, Download, Upload), each with a progress bar.
private struct PhaseTrack: View {
    /// The shared model.
    let model: SpeedTestModel

    /// The three steps side by side.
    var body: some View {
        HStack(spacing: 10) {
            step("Ping", for: .latency, tint: Theme.latency)
            step("Download", for: .download, tint: Theme.download)
            step("Upload", for: .upload, tint: Theme.upload)
        }
        .frame(maxWidth: 520)
    }

    /// One step's label and bar.
    ///
    /// - Parameters:
    ///   - title: The label.
    ///   - phase: The phase the step stands for.
    ///   - tint: The bar's colour.
    private func step(_ title: String, for phase: SpeedTestPhase, tint: Color) -> some View {
        let progress = progress(of: phase)
        return VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(Theme.rounded(11, weight: .semibold))
                .textCase(.uppercase)
                .tracking(1)
                .foregroundStyle(progress > 0 ? .white : .white.opacity(0.4))
            // A capsule track with a filled capsule on top, as wide as the progress.
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.08))
                    Capsule()
                        .fill(tint)
                        .frame(width: geometry.size.width * progress)
                        .shadow(color: tint.opacity(0.8), radius: 4)
                }
            }
            .frame(height: 4)
            .animation(.linear(duration: 0.15), value: progress)
        }
    }

    /// How far a step has got, from 0 to 1.
    ///
    /// - Parameter phase: The step.
    private func progress(of phase: SpeedTestPhase) -> Double {
        let order: [SpeedTestPhase] = [.connecting, .latency, .download, .upload]
        if model.status == .finished { return 1 }
        // `firstIndex(of:)` returns an Optional index. `guard let` exits
        // early when either lookup fails, keeping the main path unindented.
        guard model.isRunning,
              let current = model.phase.flatMap({ order.firstIndex(of: $0) }),
              let mine = order.firstIndex(of: phase)
        else { return 0 }
        if mine < current { return 1 }
        if mine == current { return model.phaseProgress }
        return 0
    }
}
