import RoadrunnerCore
import SwiftUI

/// The big speed dial: a 270° arc that fills with a glowing gradient.
struct GaugeView: View {
    /// The speed to show, in Mbps.
    let mbps: Double
    /// Which transfer, for the colours. `nil` shows a neutral dial.
    let direction: Direction?

    /// The arc's sweep, as a fraction of a full circle. 0.75 is 270°.
    private let sweep = 0.75
    /// Where the arc starts, in degrees clockwise from 3 o'clock. 135° is
    /// bottom-left, so the gap sits at the bottom.
    private let startAngle = 135.0

    /// The dial, sized to the largest square that fits.
    var body: some View {
        // `GeometryReader` hands us the space the parent offers, so the dial
        // can scale with the window.
        GeometryReader { geometry in
            let size = min(geometry.size.width, geometry.size.height)
            let lineWidth = size * 0.055
            let fraction = GaugeScale.fraction(forMbps: mbps)
            let colors = Theme.colors(for: direction)

            ZStack {
                // The empty track.
                arc(to: 1)
                    .stroke(Color.white.opacity(0.07), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))

                // The filled part. An `AngularGradient` sweeps colour around a
                // centre point. The arc is drawn from 0° and then rotated, so
                // the gradient's 0°…270° lines up with the arc before rotation.
                arc(to: fraction)
                    .stroke(
                        AngularGradient(colors: colors, center: .center, startAngle: .zero, endAngle: .degrees(360 * sweep)),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    // Two shadows in the arc's own colour make it glow.
                    .shadow(color: colors[1].opacity(0.7), radius: lineWidth * 0.6)
                    .shadow(color: colors[0].opacity(0.4), radius: lineWidth * 1.6)

                ticks(size: size)

                // A bright dot riding the arc's leading edge.
                Circle()
                    .fill(.white)
                    .frame(width: lineWidth * 0.55, height: lineWidth * 0.55)
                    .shadow(color: colors[1], radius: 8)
                    .offset(x: size / 2 - lineWidth / 2 - 4)
                    // Rotating (rather than moving) the dot makes the animation
                    // follow the circle instead of cutting straight across it.
                    .rotationEffect(.degrees(startAngle + 360 * sweep * fraction))
                    .opacity(fraction > 0.001 ? 1 : 0)
            }
            .padding(lineWidth / 2 + 4)
            .frame(width: size, height: size)
            // Centre the square in whatever space we were given.
            .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
            // Ease toward each new reading. Readings arrive 10 times a second,
            // so this turns steps into a smooth sweep.
            .animation(.smooth(duration: 0.35), value: fraction)
            .animation(.easeInOut(duration: 0.5), value: direction)
        }
    }

    /// A circle trimmed to part of the dial's sweep.
    ///
    /// `trim(from:to:)` keeps a fraction of a shape's outline. A circle's
    /// outline starts at 3 o'clock and runs clockwise.
    ///
    /// - Parameter fraction: How much of the 270° sweep to draw, 0 to 1.
    /// - Returns: The arc, rotated into place.
    private func arc(to fraction: Double) -> some Shape {
        Circle()
            .trim(from: 0, to: sweep * fraction)
            .rotation(.degrees(startAngle))
    }

    /// The tick marks and their labels, inside the arc.
    ///
    /// - Parameter size: The dial's width.
    private func ticks(size: CGFloat) -> some View {
        // `ForEach` over the tick indices builds one label per tick. `id: \.self`
        // says the index itself identifies each one.
        ForEach(GaugeScale.ticks.indices, id: \.self) { index in
            let tick = GaugeScale.ticks[index]
            let angle = Angle.degrees(startAngle + 360 * sweep * GaugeScale.fraction(ofTick: index))
            let lit = mbps >= tick && direction != nil
            // Just inside the arc, clear of the readout in the middle.
            let radius = size * 0.385
            Text(GaugeScale.label(forTick: tick))
                .font(Theme.rounded(size * 0.034, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(lit ? Color.white : Color.white.opacity(0.35))
                .offset(x: cos(angle.radians) * radius, y: sin(angle.radians) * radius)
        }
    }
}
