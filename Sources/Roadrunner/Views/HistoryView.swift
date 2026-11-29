import AppKit
import Charts
import RoadrunnerCore
import SwiftUI

/// Past results: summary numbers, a trend chart, and a list.
struct HistoryView: View {
    /// The shared model.
    let model: SpeedTestModel

    /// Whether the "Clear history?" confirmation is showing.
    @State private var confirmingClear = false
    /// Whether "Copied" is showing on the CSV button.
    @State private var copiedCSV = false

    /// The history screen, or an empty-state message.
    var body: some View {
        if model.history.isEmpty {
            // A system view for "nothing here yet", with an icon and text.
            ContentUnavailableView {
                Label("No tests yet", systemImage: "gauge.with.dots.needle.0percent")
            } description: {
                Text("Finished tests are saved here, so you can see how your connection changes over time.")
            }
            .foregroundStyle(.white.opacity(0.7))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 14) {
                summaryRow
                trendChart
                    .frame(height: 190)
                toolbar
                resultList
            }
        }
    }

    /// Four headline numbers across the history.
    private var summaryRow: some View {
        let downloads = model.history.map(\.download.mbps)
        let uploads = model.history.map(\.upload.mbps)
        let pings = model.history.map(\.idleLatency.median)
        // `max()` returns an Optional (an empty array has no max); `?? 0` gives a fallback.
        return HStack(spacing: 12) {
            MetricCard(title: "Tests", symbol: "number", tint: .white,
                       value: ("\(model.history.count)", ""), detail: nil, isActive: false)
            MetricCard(title: "Avg download", symbol: "arrow.down.circle.fill", tint: Theme.download,
                       value: SpeedText.parts(mbps: average(downloads)),
                       detail: "Best \(SpeedText.format(mbps: downloads.max() ?? 0))", isActive: false)
            MetricCard(title: "Avg upload", symbol: "arrow.up.circle.fill", tint: Theme.upload,
                       value: SpeedText.parts(mbps: average(uploads)),
                       detail: "Best \(SpeedText.format(mbps: uploads.max() ?? 0))", isActive: false)
            MetricCard(title: "Avg ping", symbol: "timer", tint: Theme.latency,
                       value: (String(format: "%.0f", average(pings)), "ms"),
                       detail: "Best \(SpeedText.latency(ms: pings.min() ?? 0))", isActive: false)
        }
    }

    /// Download and upload over time.
    private var trendChart: some View {
        Chart {
            // Two loops inside one chart: one series per direction.
            ForEach(model.history) { result in
                LineMark(x: .value("Date", result.date), y: .value("Mbps", result.download.mbps),
                         series: .value("Direction", "Download"))
                    .foregroundStyle(by: .value("Direction", "Download"))
                PointMark(x: .value("Date", result.date), y: .value("Mbps", result.download.mbps))
                    .foregroundStyle(by: .value("Direction", "Download"))
                    .symbolSize(28)
            }
            ForEach(model.history) { result in
                LineMark(x: .value("Date", result.date), y: .value("Mbps", result.upload.mbps),
                         series: .value("Direction", "Upload"))
                    .foregroundStyle(by: .value("Direction", "Upload"))
                PointMark(x: .value("Date", result.date), y: .value("Mbps", result.upload.mbps))
                    .foregroundStyle(by: .value("Direction", "Upload"))
                    .symbolSize(28)
            }
        }
        .chartForegroundStyleScale(["Download": Theme.download, "Upload": Theme.upload])
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine().foregroundStyle(.white.opacity(0.06))
                AxisValueLabel {
                    if let mbps = value.as(Double.self) { Text(SpeedText.compact(mbps: mbps)) }
                }
                .foregroundStyle(.white.opacity(0.4))
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                AxisGridLine().foregroundStyle(.white.opacity(0.06))
                AxisValueLabel().foregroundStyle(.white.opacity(0.4))
            }
        }
        .chartLegend(position: .top, alignment: .trailing)
        .padding(14)
        .glassPanel(cornerRadius: 16)
    }

    /// The list's heading and its actions.
    private var toolbar: some View {
        HStack {
            Text("All tests")
                .font(Theme.rounded(13, weight: .semibold))
                .textCase(.uppercase)
                .tracking(1)
                .foregroundStyle(.white.opacity(0.6))
            if let error = model.historyError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(Theme.upload)
            }
            Spacer()
            Button(copiedCSV ? "Copied" : "Copy CSV", systemImage: copiedCSV ? "checkmark" : "tablecells") {
                copyCSV()
            }
            Button("Show File", systemImage: "folder") {
                NSWorkspace.shared.activateFileViewerSelecting([model.historyFileURL])
            }
            Button("Clear…", systemImage: "trash", role: .destructive) {
                confirmingClear = true
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        // A confirmation sheet, shown while `confirmingClear` is true. `$`
        // passes a binding, so the dialog can set it back to false when closed.
        .confirmationDialog("Clear all \(model.history.count) results?", isPresented: $confirmingClear) {
            Button("Clear History", role: .destructive) { model.clearHistory() }
        } message: {
            Text("This can't be undone.")
        }
    }

    /// One row per result, newest first.
    private var resultList: some View {
        ScrollView {
            // `LazyVStack` only builds rows as they scroll into view, so a
            // long history stays quick.
            LazyVStack(spacing: 8) {
                ForEach(model.history) { result in
                    HistoryRow(result: result)
                        .contextMenu {
                            Button("Copy Summary") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(result.summary, forType: .string)
                            }
                            Divider()
                            Button("Delete", role: .destructive) { model.delete(result) }
                        }
                }
            }
        }
        .scrollIndicators(.automatic)
    }

    /// The mean of some numbers, or 0 for none.
    ///
    /// - Parameter values: The numbers.
    private func average(_ values: [Double]) -> Double {
        values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
    }

    /// Copies the whole history as CSV.
    private func copyCSV() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(model.history.csv, forType: .string)
        copiedCSV = true
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            copiedCSV = false
        }
    }
}

/// One past result in the list.
private struct HistoryRow: View {
    /// The result to show.
    let result: SpeedTestResult

    /// The row: when and where on the left, the numbers on the right.
    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(result.date.formatted(date: .abbreviated, time: .shortened))
                    .font(Theme.rounded(14, weight: .semibold))
                    .foregroundStyle(.white)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.5))
            }
            Spacer()
            reading(SpeedText.format(mbps: result.download.mbps), symbol: "arrow.down", tint: Theme.download)
            reading(SpeedText.format(mbps: result.upload.mbps), symbol: "arrow.up", tint: Theme.upload)
            reading(SpeedText.latency(ms: result.idleLatency.median), symbol: "timer", tint: Theme.latency)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .glassPanel(cornerRadius: 12)
    }

    /// Server and network, such as "Dallas · DFW · Wi-Fi".
    private var subtitle: String {
        // `compactMap` drops the nils, so missing parts leave no stray dots.
        [result.server?.displayName, result.network].compactMap { $0 }.joined(separator: " · ")
    }

    /// One number with its icon, in a fixed-width column so rows line up.
    ///
    /// - Parameters:
    ///   - text: The formatted number.
    ///   - symbol: The SF Symbol.
    ///   - tint: The colour.
    private func reading(_ text: String, symbol: String, tint: Color) -> some View {
        Label(text, systemImage: symbol)
            .font(Theme.rounded(14, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(tint)
            .frame(width: 110, alignment: .trailing)
    }
}
