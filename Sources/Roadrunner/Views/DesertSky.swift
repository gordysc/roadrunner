import SwiftUI

/// The window background: a night sky with a glowing horizon and speed streaks.
struct DesertSky: View {
    /// How fast the streaks fly, from 0 (drifting) to 1 (flat out).
    let intensity: Double
    /// The streaks' colour.
    let tint: Color

    /// The layered background.
    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.night, Theme.dusk], startPoint: .top, endPoint: .bottom)

            // An ellipse of light sitting on the bottom edge, like a sunset
            // just below the horizon. It brightens as the speed climbs.
            RadialGradient(
                colors: [Theme.ember.opacity(0.28 + 0.2 * intensity), .clear],
                center: .bottom,
                startRadius: 0,
                endRadius: 520
            )
            .scaleEffect(x: 1.8, y: 1, anchor: .bottom)
            .animation(.smooth(duration: 0.8), value: intensity)

            SpeedStreaks(intensity: intensity, tint: tint)
        }
        // Extend under the hidden title bar too.
        .ignoresSafeArea()
    }
}

/// Horizontal light streaks that fly right to left, faster as the speed climbs.
private struct SpeedStreaks: View {
    /// How fast the streaks fly, from 0 to 1.
    let intensity: Double
    /// The streaks' colour.
    let tint: Color

    /// The moving streaks.
    ///
    /// `@State` keeps the same `StreakField` object across redraws. It's a
    /// class, so the canvas can move the streaks forward in place each frame.
    @State private var field = StreakField()

    /// A canvas redrawn every display frame.
    var body: some View {
        // `TimelineView(.animation)` re-runs its content once per frame,
        // passing the frame's time. `Canvas` then draws with immediate-mode
        // calls, which is far cheaper than 50 separate SwiftUI shape views.
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                field.advance(to: timeline.date, intensity: intensity)
                for streak in field.streaks {
                    let y = streak.y * size.height
                    let head = CGPoint(x: streak.x * size.width, y: y)
                    let tail = CGPoint(x: (streak.x + streak.length) * size.width, y: y)
                    var path = Path()
                    path.move(to: head)
                    path.addLine(to: tail)
                    // Bright at the head, fading out at the tail.
                    let alpha = streak.alpha * (0.25 + 0.75 * intensity)
                    context.stroke(
                        path,
                        with: .linearGradient(
                            Gradient(colors: [tint.opacity(alpha), tint.opacity(0)]),
                            startPoint: head,
                            endPoint: tail
                        ),
                        style: StrokeStyle(lineWidth: streak.thickness, lineCap: .round)
                    )
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// The positions of the background streaks.
///
/// A `class`, not a `struct`: the canvas changes it every frame, and a
/// struct in `@State` would make each change a state update and redraw the
/// view again, in a loop. A class's properties change without SwiftUI
/// noticing, which is what we want here.
@MainActor
private final class StreakField {
    /// One streak. Positions are fractions of the canvas, so resizing the window just works.
    struct Streak {
        /// The head's horizontal position, 0 (left edge) to 1 (right edge).
        var x: Double
        /// The vertical position, 0 (top) to 1 (bottom).
        var y: Double
        /// Length as a fraction of the width.
        var length: Double
        /// Relative speed, so streaks don't all move together.
        var speed: Double
        /// Line width in points.
        var thickness: Double
        /// Peak opacity.
        var alpha: Double
    }

    /// Every streak.
    private(set) var streaks: [Streak]
    /// The time of the last frame, to work out how far to move.
    private var lastFrame: Date?
    /// The intensity, eased toward the target so speed changes feel smooth.
    private var easedIntensity: Double = 0

    /// Scatters streaks across the canvas.
    init() {
        streaks = (0..<48).map { _ in Self.randomStreak(x: .random(in: 0...1)) }
    }

    /// Moves every streak forward to `date`.
    ///
    /// - Parameters:
    ///   - date: The frame's time.
    ///   - intensity: The target speed, from 0 to 1.
    func advance(to date: Date, intensity: Double) {
        // Cap the step, so a long pause (window hidden) doesn't teleport everything.
        let dt = min(date.timeIntervalSince(lastFrame ?? date), 0.1)
        lastFrame = date
        easedIntensity += (intensity - easedIntensity) * min(dt * 3, 1)
        let pace = 0.02 + easedIntensity * 1.4
        for index in streaks.indices {
            streaks[index].x -= streaks[index].speed * pace * dt
            // Off the left edge: respawn just past the right edge.
            if streaks[index].x + streaks[index].length < 0 {
                streaks[index] = Self.randomStreak(x: 1 + .random(in: 0...0.3))
            }
        }
    }

    /// A streak with random size and speed.
    ///
    /// - Parameter x: Where its head starts.
    private static func randomStreak(x: Double) -> Streak {
        Streak(
            x: x,
            y: .random(in: 0.04...0.96),
            length: .random(in: 0.05...0.22),
            speed: .random(in: 0.5...1.5),
            thickness: .random(in: 0.6...2.2),
            alpha: .random(in: 0.15...0.55)
        )
    }
}
