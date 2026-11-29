import RoadrunnerCore
import SwiftUI

/// Roadrunner's colours: a desert night sky, with neon for the readings.
enum Theme {
    /// The sky at the top of the window: near-black indigo.
    static let night = Color(red: 0.035, green: 0.03, blue: 0.09)
    /// The sky lower down: dark plum.
    static let dusk = Color(red: 0.16, green: 0.05, blue: 0.19)
    /// The glow on the horizon.
    static let ember = Color(red: 1.0, green: 0.42, blue: 0.17)

    /// Download's main colour: electric cyan.
    static let download = Color(red: 0.22, green: 0.90, blue: 1.0)
    /// Download's second colour, for gradients.
    static let downloadDeep = Color(red: 0.20, green: 0.45, blue: 1.0)
    /// Upload's main colour: amber.
    static let upload = Color(red: 1.0, green: 0.70, blue: 0.25)
    /// Upload's second colour, for gradients.
    static let uploadDeep = Color(red: 1.0, green: 0.25, blue: 0.50)
    /// Latency's colour: lime.
    static let latency = Color(red: 0.62, green: 1.0, blue: 0.45)
    /// Jitter's colour: lavender.
    static let jitter = Color(red: 0.75, green: 0.62, blue: 1.0)

    /// The two gradient colours for a transfer, or a neutral pair for none.
    ///
    /// - Parameter direction: The transfer, or `nil`.
    static func colors(for direction: Direction?) -> [Color] {
        switch direction {
        case .download: [downloadDeep, download]
        case .upload: [uploadDeep, upload]
        case nil: [Color.white.opacity(0.35), Color.white.opacity(0.6)]
        }
    }

    /// The main colour for a transfer.
    ///
    /// - Parameter direction: The transfer.
    static func color(for direction: Direction) -> Color {
        direction == .download ? download : upload
    }

    /// The rounded system font, used for every number.
    ///
    /// - Parameters:
    ///   - size: Point size.
    ///   - weight: Font weight.
    static func rounded(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

// An extension on `View` adds a modifier every view can use, like the
// built-in `.padding()`.
extension View {
    /// A frosted panel behind the view.
    ///
    /// On macOS 26 and later this is Liquid Glass; on macOS 15 it falls back
    /// to a blurred material. `#available` checks the OS at run time, so one
    /// build runs on both.
    ///
    /// - Parameter cornerRadius: The panel's corner radius.
    /// - Returns: The view on its panel.
    @ViewBuilder
    func glassPanel(cornerRadius: CGFloat = 18) -> some View {
        // `@ViewBuilder` lets the two branches return different view types.
        // Without it, a function must return exactly one concrete type.
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(macOS 26.0, *) {
            self
                .glassEffect(.regular.tint(Color.white.opacity(0.02)), in: shape)
                .overlay(shape.strokeBorder(Color.white.opacity(0.07), lineWidth: 1))
        } else {
            self
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
        }
    }
}
