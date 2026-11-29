import Foundation
import Observation
import RoadrunnerCore

/// One live reading, for the throughput chart.
struct ThroughputSample: Identifiable, Hashable {
    /// A running number, unique within one test.
    let id: Int
    /// Which transfer it belongs to.
    let direction: Direction
    /// Seconds since that transfer started.
    let elapsed: TimeInterval
    /// The speed at that moment.
    let mbps: Double
}

/// The single source of truth the whole UI reads and drives.
///
/// It runs the engine, turns each event into state the views can show, and
/// keeps the history. Views never change its state directly; they call
/// `start()`, `cancel()` and the history methods.
///
/// `@Observable` tracks which properties each view's `body` reads, and
/// redraws only those views when one of them changes.
@MainActor
@Observable
final class SpeedTestModel {
    /// Where a test run stands.
    enum Status: Equatable {
        /// Nothing has run yet, or the last run was stopped.
        case idle
        /// A test is running.
        case running
        /// The last test finished; its result is in ``latestResult``.
        case finished
        /// The last test failed, with a message to show.
        case failed(String)
    }

    // MARK: - Run state

    /// Where the current run stands.
    private(set) var status: Status = .idle
    /// The step the running test is on, or `nil` when not running.
    private(set) var phase: SpeedTestPhase?
    /// How far through the current phase, from 0 to 1.
    private(set) var phaseProgress: Double = 0
    /// The latest live speed during a transfer.
    private(set) var liveMbps: Double = 0
    /// The server answering this run.
    private(set) var server: ServerInfo?
    /// The idle pings so far.
    private(set) var pings: [Double] = []
    /// The idle ping summary, once the pings are done.
    private(set) var idleLatency: LatencyStats?
    /// Pings taken during each transfer so far.
    private(set) var loadedPings: [Direction: [Double]] = [:]
    /// Finished transfers in this run.
    private(set) var transfers: [Direction: TransferSummary] = [:]
    /// Live readings for the chart.
    private(set) var samples: [ThroughputSample] = []
    /// The most recent finished result.
    private(set) var latestResult: SpeedTestResult?
    /// The seconds per transfer for the current run, for the chart's axis.
    private(set) var transferDuration: TimeInterval = TimeInterval(Preferences.defaultDuration)

    // MARK: - History

    /// Every saved result, newest first.
    private(set) var history: [SpeedTestResult] = []
    /// Why the history couldn't load or save, if it couldn't.
    private(set) var historyError: String?

    /// Watches the connection type.
    let network = NetworkMonitor()

    /// Whether the launch-time test has been considered, so it runs at most once.
    private var handledLaunch = false

    /// The task running the current test, so `cancel()` can stop it.
    private var runTask: Task<Void, Never>?
    /// Reads and writes the history file.
    private let store = HistoryStore()

    /// Loads the saved history.
    init() {
        // `do`/`catch` handles a thrown error right here, so a corrupt file
        // shows a message instead of stopping the app.
        do {
            history = try store.load()
        } catch {
            historyError = "Couldn't read history: \(error.localizedDescription)"
        }
    }

    // MARK: - Derived state

    /// Whether a test is running.
    var isRunning: Bool { status == .running }

    /// The transfer the gauge is showing, or `nil` when it's showing none.
    var gaugeDirection: Direction? {
        switch phase {
        case .download: .download
        case .upload: .upload
        default: status == .finished ? .download : nil
        }
    }

    /// The speed the gauge shows: live during a transfer, the download result when finished.
    var gaugeMbps: Double {
        switch phase {
        case .download, .upload: liveMbps
        default: status == .finished ? (latestResult?.download.mbps ?? 0) : 0
        }
    }

    /// The speed for one direction's card: the result if done, else the live
    /// speed if that transfer is running.
    ///
    /// - Parameter direction: Which card.
    /// - Returns: Mbps, or `nil` if there's nothing to show yet.
    func displayedMbps(_ direction: Direction) -> Double? {
        if let done = transfers[direction] { return done.mbps }
        return gaugeDirection == direction && isRunning ? liveMbps : nil
    }

    /// The median ping during one direction's transfer so far.
    ///
    /// - Parameter direction: Which transfer.
    /// - Returns: Milliseconds, or `nil` if no loaded ping has come back yet.
    func loadedMedian(_ direction: Direction) -> Double? {
        // `flatMap` on an Optional: if the array exists, run the closure on
        // it, which itself may return nil. A missing array or an empty one both give nil.
        loadedPings[direction].flatMap { LatencyStats(samples: $0)?.median }
    }

    /// The idle ping to show: the summary if done, else the median so far.
    var displayedPing: Double? {
        idleLatency?.median ?? LatencyStats(samples: pings)?.median
    }

    /// The jitter to show: the summary if done, else the jitter so far.
    var displayedJitter: Double? {
        idleLatency?.jitter ?? (pings.count > 1 ? LatencyStats(samples: pings)?.jitter : nil)
    }

    // MARK: - Running

    /// Starts a test with the saved settings. Does nothing if one is running.
    func start() {
        guard !isRunning else { return }
        let config = Preferences.configuration()
        reset()
        transferDuration = config.transferDuration
        status = .running

        // This `Task` inherits the main actor from `start()`, so every state
        // change in `run` happens on the main thread, as SwiftUI needs.
        runTask = Task {
            await run(SpeedTest(configuration: config))
        }
    }

    /// Starts a test if the "run on launch" setting is on. Only acts on the first call.
    func startIfRunOnLaunch() {
        guard !handledLaunch else { return }
        handledLaunch = true
        if UserDefaults.standard.bool(forKey: Preferences.runOnLaunchKey) {
            start()
        }
    }

    /// Stops the running test. Nothing from it is saved.
    func cancel() {
        runTask?.cancel()
        runTask = nil
        status = .idle
        phase = nil
        liveMbps = 0
    }

    /// Clears the previous run's state.
    private func reset() {
        phase = nil
        phaseProgress = 0
        liveMbps = 0
        server = nil
        pings = []
        idleLatency = nil
        loadedPings = [:]
        transfers = [:]
        samples = []
        latestResult = nil
    }

    /// Runs the engine and handles its events until it ends.
    ///
    /// - Parameter test: The configured engine.
    private func run(_ test: SpeedTest) async {
        do {
            // `for try await` waits for each event as it arrives. Leaving the
            // loop (or this task being cancelled) also cancels the test.
            for try await event in test.run() {
                // An event may already be on its way when `cancel()` runs.
                // Drop it, or a stopped run could write into the next one.
                guard !Task.isCancelled else { return }
                handle(event)
            }
        } catch {
            // A cancelled task lands here too; `cancel()` already set the state.
            guard !Task.isCancelled else { return }
            status = .failed(error.localizedDescription)
            phase = nil
            liveMbps = 0
        }
    }

    /// Applies one event to the state.
    ///
    /// - Parameter event: The engine's event.
    private func handle(_ event: SpeedTestEvent) {
        // `switch` over an enum must cover every case, so adding an event in
        // the engine makes this fail to compile until it's handled here.
        switch event {
        case .server(let info):
            server = info

        case .phase(let newPhase):
            phase = newPhase
            phaseProgress = 0
            liveMbps = 0

        case .ping(let ms, let index, let total):
            pings.append(ms)
            phaseProgress = Double(index + 1) / Double(total)

        case .idleLatency(let stats):
            idleLatency = stats

        case .throughput(let direction, let elapsed, let mbps):
            liveMbps = mbps
            phaseProgress = min(elapsed / transferDuration, 1)
            samples.append(ThroughputSample(id: samples.count, direction: direction, elapsed: elapsed, mbps: mbps))

        case .loadedPing(let direction, let ms):
            // `default:` gives a starting value when the key is missing, so
            // `append` always has an array to add to.
            loadedPings[direction, default: []].append(ms)

        case .transfer(let direction, let summary):
            transfers[direction] = summary

        case .finished(var result):
            result.network = network.kind.label
            latestResult = result
            status = .finished
            phase = nil
            liveMbps = 0
            history.insert(result, at: 0)
            saveHistory()
        }
    }

    // MARK: - History

    /// Deletes one result from the history.
    ///
    /// - Parameter result: The result to remove.
    func delete(_ result: SpeedTestResult) {
        history.removeAll { $0.id == result.id }
        saveHistory()
    }

    /// Deletes every result.
    func clearHistory() {
        history.removeAll()
        saveHistory()
    }

    /// The history file, for "Show in Finder".
    var historyFileURL: URL { store.fileURL }

    /// Writes the history to disk, noting any error for the UI.
    private func saveHistory() {
        do {
            try store.save(history)
            historyError = nil
        } catch {
            historyError = "Couldn't save history: \(error.localizedDescription)"
        }
    }
}
