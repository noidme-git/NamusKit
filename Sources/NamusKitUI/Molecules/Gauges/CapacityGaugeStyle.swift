import SwiftUI

/// A gauge drawn as a bar filled from its start to its value: a rating's histogram, how much of a deal is claimed, how
/// complete a profile is.
///
/// The label and the current value's label sit in a line above the bar, in the theme's footnote type, the label in
/// the primary text colour and the value in the secondary one; at accessibility text sizes the value sits under the
/// label, so neither is squeezed. The bar is the kit's filled track, filled to the value
/// in the style's tone, so it reads as the kit's sliders do. Its value is kept within the gauge's range.
///
/// The words meet the gauge's top and its sides, so it keeps room there for the marks Devanagari, Tamil and Telugu
/// draw past a line's box, as ``TextMarkRoom`` keeps: the label starts, and the value's label ends, the theme's
/// smallest spacing in from its sides, grown with the text, and the bar sits as far in. A view that holds the gauge
/// keeps room only where its own words meet its edges.
///
/// ```swift
/// Gauge(value: claimed) {
///     Text("Claimed")
/// } currentValueLabel: {
///     Text(claimed, format: .percent)
/// }
/// .gaugeStyle(.capacity(tone: .warning))
/// ```
///
/// VoiceOver reads the gauge as one element: its label, and its value as a whole percentage, rounded down so it says
/// "100 percent" only when it's full. It doesn't read the current value's label, so give one that says the same
/// percentage, or none: a count or any other figure in it would reach only the people who see it. It writes nothing
/// to the log; the view that sets its value writes the change.
///
/// Don't use it for progress that moves on its own, such as a download: that's a `ProgressView`.
///
/// - Made of: the gauge's labels in text looks, over the kit's filled track, with ``TextMarkRoom`` at its top and
///   sides.
/// - Used by: ``ThresholdNote``, ``HistogramRow``, ``QuotaMeter``, ``PollOptionRow``, and an app's histograms, claimed
///   deals and profile completeness,
///   and ``DealCard``'s share claimed.
public struct CapacityGaugeStyle: GaugeStyle {
    private let tone: Tone

    /// Creates the style.
    ///
    /// - Parameter tone: The colour of the filled part: the accent by default.
    public init(tone: Tone = .accent) {
        self.tone = tone
    }

    /// Draws the gauge.
    public func makeBody(configuration: Configuration) -> some View {
        CapacityGauge(configuration: configuration, tone: tone)
    }

    /// The edges the gauge's words meet, where it keeps ``TextMarkRoom``: its top and its sides. The bar is at its
    /// bottom.
    nonisolated static let textMarkEdges: Edge.Set = [.top, .horizontal]
}

extension GaugeStyle where Self == CapacityGaugeStyle {
    /// A bar filled to the gauge's value, in the accent.
    public static var capacity: CapacityGaugeStyle {
        CapacityGaugeStyle()
    }

    /// A bar filled to the gauge's value, in `tone`.
    public static func capacity(tone: Tone) -> CapacityGaugeStyle {
        CapacityGaugeStyle(tone: tone)
    }
}

/// A capacity gauge's labels and bar.
private struct CapacityGauge: View {
    let configuration: GaugeStyleConfiguration
    let tone: Tone

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let labels = theme.sideBySideLayout(
            alignment: .firstTextBaseline,
            spacing: theme.spacing.small,
            stackedSpacing: theme.spacing.xxSmall
        )
        VStack(alignment: .leading, spacing: theme.spacing.xSmall) {
            labels {
                configuration.label
                    .textLook(TextLook(.footnote, coloring: .primary))
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let currentValueLabel = configuration.currentValueLabel {
                    currentValueLabel
                        .textLook(TextLook(.footnote, usesMonospacedDigits: true))
                }
            }
            FilledTrack(filled: 0...GaugeLook.fraction(configuration.value), tone: tone)
        }
        .textMarkRoom(CapacityGaugeStyle.textMarkEdges)
        .gaugeAccessibility(configuration)
    }
}

#Preview("Capacity gauge") {
    ThemesPreview {
        VStack(spacing: 12) {
            Gauge(value: 0.67) {
                Text(verbatim: "5 stars")
            } currentValueLabel: {
                Text(verbatim: "67%")
            }
            Gauge(value: 0.85) {
                Text(verbatim: "Claimed")
            } currentValueLabel: {
                Text(verbatim: "85%")
            }
            .gaugeStyle(.capacity(tone: .warning))
        }
        .gaugeStyle(.capacity)
        .frame(width: 160)
    }
}
