import SwiftUI

/// A glass card with one reading, such as Download 543 Mbps.
struct MetricCard: View {
    /// The card's heading.
    let title: String
    /// The SF Symbol beside the heading.
    let symbol: String
    /// The accent colour.
    let tint: Color
    /// The number and unit, or `nil` to show a dash.
    let value: (value: String, unit: String)?
    /// A small line under the number, if any.
    let detail: String?
    /// Whether this reading is being measured right now. Active cards glow.
    let isActive: Bool

    /// The card.
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: symbol)
                .font(Theme.rounded(12, weight: .semibold))
                .textCase(.uppercase)
                .tracking(1)
                .foregroundStyle(tint)

            // `firstTextBaseline` lines the unit up with the bottom of the
            // number's letters, not the bottom of its (taller) frame.
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value?.value ?? "—")
                    .font(Theme.rounded(30, weight: .bold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(.white)
                if let unit = value?.unit {
                    Text(unit)
                        .font(Theme.rounded(13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
            .animation(.snappy, value: value?.value)

            Text(detail ?? " ")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.5))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .glassPanel(cornerRadius: 16)
        .overlay {
            // A coloured rim that fades in while this card's phase runs.
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(tint.opacity(isActive ? 0.7 : 0), lineWidth: 1.5)
                .shadow(color: tint.opacity(isActive ? 0.6 : 0), radius: 8)
        }
        .animation(.easeInOut(duration: 0.4), value: isActive)
    }
}
