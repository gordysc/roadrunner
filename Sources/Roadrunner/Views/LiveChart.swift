import Charts
import RoadrunnerCore
import SwiftUI

/// A line chart of the live readings, download and upload overlaid.
struct LiveChart: View {
    /// The readings so far.
    let samples: [ThroughputSample]
    /// Seconds per transfer, for the x axis.
    let duration: TimeInterval

    /// The chart in a glass panel, or a hint before any data.
    var body: some View {
        ZStack {
            if samples.isEmpty {
                Label("Live throughput shows here during a test", systemImage: "chart.xyaxis.line")
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.35))
            } else {
                chart
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(14)
        .glassPanel(cornerRadius: 16)
    }

    /// The top of the y axis.
    ///
    /// An upload's first half-second reads far too high: the Mac fills its
    /// send buffers faster than the network can drain them. Scaling to that
    /// spike would flatten the real lines, so the scale ignores the first
    /// second (the result ignores the first two anyway).
    private var yCeiling: Double {
        let settled = samples.filter { $0.elapsed >= 1 }.map(\.mbps)
        // Before a second has passed there's nothing settled yet, so use everything.
        let peak = (settled.isEmpty ? samples.map(\.mbps) : settled).max() ?? 0
        return max(peak * 1.15, 1)
    }

    /// The Swift Charts chart.
    private var chart: some View {
        // `Chart` takes a collection and a closure that returns *marks* (lines,
        // areas, points) for each element, much like `ForEach` builds views.
        Chart(samples) { sample in
            // The area under the line, faded. `series:` keeps download and
            // upload as separate shapes instead of one joined shape.
            AreaMark(
                x: .value("Seconds", sample.elapsed),
                y: .value("Mbps", sample.mbps),
                series: .value("Direction", sample.direction.title),
                stacking: .unstacked
            )
            .foregroundStyle(by: .value("Direction", sample.direction.title))
            .opacity(0.18)
            .interpolationMethod(.catmullRom)

            LineMark(
                x: .value("Seconds", sample.elapsed),
                y: .value("Mbps", sample.mbps),
                series: .value("Direction", sample.direction.title)
            )
            .foregroundStyle(by: .value("Direction", sample.direction.title))
            .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
            .interpolationMethod(.catmullRom)
        }
        // Maps each series name to its colour, so it matches the cards.
        .chartForegroundStyleScale([
            Direction.download.title: Theme.download,
            Direction.upload.title: Theme.upload,
        ])
        .chartXScale(domain: 0...max(duration, 1))
        .chartYScale(domain: 0...yCeiling)
        // Lines above the ceiling (the start-up spike) are cut off at the top
        // edge instead of drawing over the legend.
        .clipped()
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 6)) { value in
                AxisGridLine().foregroundStyle(.white.opacity(0.06))
                AxisValueLabel {
                    // `as:` asks for the value as a Double; it's Optional
                    // because the axis could hold another type.
                    if let seconds = value.as(Double.self) {
                        Text("\(Int(seconds))s")
                    }
                }
                .foregroundStyle(.white.opacity(0.4))
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine().foregroundStyle(.white.opacity(0.06))
                AxisValueLabel {
                    if let mbps = value.as(Double.self) {
                        Text(SpeedText.compact(mbps: mbps))
                    }
                }
                .foregroundStyle(.white.opacity(0.4))
            }
        }
        .chartLegend(position: .top, alignment: .trailing)
        .chartYAxisLabel("Mbps", position: .leading)
    }
}

// Display names live in the app, next to the other UI text.
extension Direction {
    /// The direction's name for display, such as `"Download"`.
    var title: String {
        switch self {
        case .download: "Download"
        case .upload: "Upload"
        }
    }
}
