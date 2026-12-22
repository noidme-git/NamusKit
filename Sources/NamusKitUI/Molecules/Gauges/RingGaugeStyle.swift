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
/// label in a small ring, it doesn't show. The label's words meet the gauge's bottom, so it keeps room below them for
/// the marks Devanagari, Tamil and Telugu draw past a line's box, as ``TextMarkRoom`` keeps.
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
/// ## As a score
///
/// A score, such as how complete a profile is or how well two people match, is this gauge and no type of its own: the
/// app gives the share, the words that say what it measures, and the tone of its band, which it decides by its own
/// thresholds, such as the warning below a third and success above two thirds. VoiceOver reads it as "Complete, 60
/// percent".
///
/// ```swift
/// Gauge(value: score) {
///     Text("Complete")
/// } currentValueLabel: {
///     Text(score, format: .percent.precision(.fractionLength(0)).rounded(rule: .down))
/// }
/// .gaugeStyle(.ring(tone: score < 1 / 3 ? .warning : score > 2 / 3 ? .success : .accent))
/// ```
///
/// Don't use it for progress that moves on its own, such as a download: that's a `ProgressView`. Don't show a score
/// the app hasn't worked out: the kit doesn't make one up.
///
/// ## Out of a number
///
/// A score out of a number, such as an average rating out of 5, reads ``Reading/outOf(_:)``: inside the ring it shows
/// "4.3" where the app gives no value label of its own, and VoiceOver reads "4.3 out of 5" in place of a percentage.
/// The score is the gauge's share of that number, so give the gauge a range from 0 to the number, `in: 0...5`: on a
/// range that starts anywhere else, such as a scale from 1 to 5, it reads short of the value. It's written as a
/// ``RatingIndicator`` writes an average, to the nearest tenth with one decimal, "4.3" or "5.0", so a ring and a
/// rating of the same average say the same.
///
/// ```swift
/// Gauge(value: rating.average, in: 0...5) {
///     Text("Average")
/// }
/// .gaugeStyle(.ring(tone: .success, reading: .outOf(5)))
/// ```
///
/// - Made of: the kit's ring renderer, filled to the value in the track's colours, the value's label inside, and the
///   label below in a text role, with ``TextMarkRoom`` below it.
/// - Used by: ``CompletenessCard``, ``MatchBreakdown``, and an app's scores, such as compatibility, and completeness.
public struct RingGaugeStyle: GaugeStyle {
    private let tone: Tone
    private let reading: Reading

    /// Creates the style.
    ///
    /// - Parameters:
    ///   - tone: The colour of the filled arc: the accent by default.
    ///   - reading: How the gauge's value is shown and read: a percentage by default.
    public init(tone: Tone = .accent, reading: Reading = .percent) {
        self.tone = tone
        self.reading = reading
    }

    /// How a ring gauge's value is shown inside it and read to VoiceOver.
    public enum Reading: Sendable, Hashable {
        /// A whole percentage, rounded down, read as "86 percent"; inside the ring, the app's value label.
        case percent
        /// A score out of `maximum`, such as a rating out of 5: the gauge's share of it, so the gauge's range runs from
        /// 0 to `maximum`. It's written as a rating indicator writes an average, to the nearest tenth with one
        /// decimal: shown as "4.3" where the app gives no value label, and read as "4.3 out of 5".
        case outOf(Int)

        /// The score shown for a gauge filled to `fraction`, or `nil` for a percentage, which shows the app's label.
        func shownText(fraction: Double) -> Text? {
            guard case .outOf(let maximum) = self else { return nil }
            return Text(Self.score(fraction, of: maximum), format: RatingIndicatorLook.averageStyle)
        }

        /// What VoiceOver hears of a gauge filled to `fraction`: a whole percentage, or "4.3 out of 5".
        func spokenValue(fraction: Double) -> ViewAccessibility.Words {
            guard case .outOf(let maximum) = self else { return PercentReading.spokenValue(fraction) }
            let score = Self.score(fraction, of: maximum)
            return .kit(LocalizedStringResource(
                "\(score, format: RatingIndicatorLook.averageStyle) out of \(maximum, format: .number)",
                bundle: #bundle,
                comment: "VoiceOver's reading of a score shown in a ring, then the most it can be: 4.3 out of 5."
            ))
        }

        /// `fraction`, kept within 0 to 1, of `maximum`: the gauge's value, where its range runs from 0 to `maximum`.
        static func score(_ fraction: Double, of maximum: Int) -> Double {
            GaugeLook.fraction(fraction) * Double(max(maximum, 0))
        }
    }

    /// Draws the gauge.
    public func makeBody(configuration: Configuration) -> some View {
        RingGauge(configuration: configuration, tone: tone, reading: reading)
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

    /// A ring filled to the gauge's value, in `tone`, its value shown and read as `reading`, such as a score out of 5.
    public static func ring(tone: Tone = .accent, reading: RingGaugeStyle.Reading) -> RingGaugeStyle {
        RingGaugeStyle(tone: tone, reading: reading)
    }
}

/// A ring gauge's ring, drawn by the kit's ring renderer, its value inside, and its label below.
private struct RingGauge: View {
    let configuration: GaugeStyleConfiguration
    let tone: Tone
    let reading: RingGaugeStyle.Reading

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize
    @TextScale(relativeTo: .caption) private var textScale

    var body: some View {
        let side = RingMetrics.side(controlSize, sizes: theme.sizes, textScale: textScale)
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
                } else if let score = reading.shownText(fraction: configuration.value) {
                    RingValueLabel(side: side, label: score)
                }
            }
            .frame(width: side, height: side)
            configuration.label
                .textRole(.footnote)
                .textMarkRoom(.bottom)
        }
        .gaugeAccessibility(configuration, value: reading.spokenValue(fraction: configuration.value))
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
        Gauge(value: 4.3, in: 0...5) {
            Text(verbatim: "Average")
        }
        .gaugeStyle(.ring(tone: .success, reading: .outOf(5)))
    }
}
