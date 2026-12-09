import SwiftUI

/// A gauge drawn as a ring that fills clockwise from the top to its value, with the current value's label inside it:
/// how complete a profile is, a compatibility score, a goal.
///
/// The whole ring is the palette's neutral fill, and the filled arc the style's tone's text colour, which stands out at
/// 3:1 or more on every surface. The ring is as thick as a tenth of its width, with round ends. Its size follows the
/// control size and the theme's density, 52 points across at the regular ones, from 32 at `.mini` to 80 at
/// `.extraLarge`, and grows with Dynamic Type up to half as large again. The gauge's label sits below it in the theme's
/// footnote type and the secondary text colour, and the current value's label inside it, in the caption type,
/// shrinking to fit the square inside the ring as far as 60% of its size; where it can't fit even then, as a long
/// label in a small ring, it doesn't show.
///
/// ```swift
/// Gauge(value: completeness) {
///     Text("Profile")
/// } currentValueLabel: {
///     Text(completeness, format: .percent)
/// }
/// .gaugeStyle(.ring(tone: .success))
/// .controlSize(.large)
/// ```
///
/// VoiceOver reads the gauge as one element: its label, and its value as a whole percentage, rounded down so it says
/// "100 percent" only when it's full. It doesn't read the current value's label, so give one that says the same
/// percentage, or none: a count or any other figure in it would reach only the people who see it. It writes nothing
/// to the log; the view that sets its value writes the change.
///
/// Don't use it for progress that moves on its own, such as a download: that's a `ProgressView`.
///
/// - Made of: the kit's ring renderer, filled to the value in the track's colours, the value's label inside, and the
///   label below in a text role.
/// - Used by: an app's scores and completeness.
public struct RingGaugeStyle: GaugeStyle {
    private let tone: Tone

    /// Creates the style.
    ///
    /// - Parameter tone: The colour of the filled arc: the accent by default.
    public init(tone: Tone = .accent) {
        self.tone = tone
    }

    /// Draws the gauge.
    public func makeBody(configuration: Configuration) -> some View {
        RingGauge(configuration: configuration, tone: tone)
    }
}

extension GaugeStyle where Self == RingGaugeStyle {
    /// A ring filled to the gauge's value, in the accent.
    public static var ring: RingGaugeStyle {
        RingGaugeStyle()
    }

    /// A ring filled to the gauge's value, in `tone`.
    public static func ring(tone: Tone) -> RingGaugeStyle {
        RingGaugeStyle(tone: tone)
    }
}

/// A ring gauge's ring, drawn by the kit's ring renderer, its value inside, and its label below.
private struct RingGauge: View {
    let configuration: GaugeStyleConfiguration
    let tone: Tone

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize
    @ScaledMetric(relativeTo: .caption) private var textScale: CGFloat = 100

    var body: some View {
        let side = RingMetrics.side(controlSize, density: theme.density, textScale: textScale / 100)
        VStack(spacing: theme.spacing.xSmall) {
            ZStack {
                RingRenderer(track: theme.palette.fill, arcs: [
                    RingRenderer.Arc(
                        start: 0,
                        end: GaugeLook.fraction(configuration.value),
                        color: TrackLook.fill(tone: tone, isEnabled: isEnabled, in: theme.palette)
                    )
                ])
                if let currentValueLabel = configuration.currentValueLabel {
                    RingValueLabel(side: side, label: currentValueLabel)
                }
            }
            .frame(width: side, height: side)
            configuration.label
                .textRole(.footnote)
        }
        .gaugeAccessibility(configuration)
    }
}

#Preview("Ring gauge") {
    ThemesPreview {
        Gauge(value: 0.6) {
            Text(verbatim: "Profile")
        } currentValueLabel: {
            Text(verbatim: "60%")
        }
        .gaugeStyle(.ring)
        Gauge(value: 0.9) {
            Text(verbatim: "Match")
        } currentValueLabel: {
            Text(verbatim: "90%")
        }
        .gaugeStyle(.ring(tone: .success))
        Gauge(value: 1) {
            Text(verbatim: "Done")
        }
        .gaugeStyle(.ring)
    }
}
