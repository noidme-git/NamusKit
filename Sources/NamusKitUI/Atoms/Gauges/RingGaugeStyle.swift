import SwiftUI

/// A gauge drawn as a ring that fills clockwise from the top to its value, with the current value's label inside it:
/// how complete a profile is, a compatibility score, a goal.
///
/// The whole ring is the palette's neutral fill, and the filled arc the style's tone's text colour, which stands out at
/// 3:1 or more on every surface. The ring is as thick as a tenth of its width, with round ends. Its size follows the
/// control size, 52 points across at the regular size, from 32 at `.mini` to 80 at `.extraLarge`, and grows with
/// Dynamic Type up to half as large again. The gauge's label sits below it in the theme's footnote type and the
/// secondary text colour, and the current value's label inside it, in the caption type, shrinking to fit.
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
/// "100 percent" only when it's full. It writes nothing to the log; the view that sets its value writes the change.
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

/// A ring gauge's ring, its value inside, and its label below.
private struct RingGauge: View {
    let configuration: GaugeStyleConfiguration
    let tone: Tone

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize
    @ScaledMetric(relativeTo: .caption) private var textScale: CGFloat = 100

    var body: some View {
        let side = RingGaugeMetrics.side(controlSize, textScale: textScale / 100)
        VStack(spacing: theme.spacing.xSmall) {
            ZStack {
                RingArc(fraction: 1)
                    .fill(theme.palette.fill)
                RingArc(fraction: GaugeLook.fraction(configuration.value))
                    .fill(SliderTrackLook.fill(tone: tone, isEnabled: isEnabled, in: theme.palette))
                if let currentValueLabel = configuration.currentValueLabel {
                    currentValueLabel
                        .font(theme.typography.font(.caption).weight(.semibold).monospacedDigit())
                        .foregroundStyle(theme.palette.primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(RingGaugeMetrics.minimumLabelScale)
                        .padding(theme.spacing.small)
                }
            }
            .frame(width: side, height: side)
            configuration.label
                .textAppearance(.footnote, color: theme.palette.secondaryText)
        }
        .gaugeAccessibility(configuration)
    }
}

/// The sizes of a ring gauge.
enum RingGaugeMetrics {
    /// How far the ring grows with Dynamic Type: with the text, up to half as large again.
    static let maximumGrowth: CGFloat = 1.5
    /// The ring's thickness, as a share of its width.
    static let thicknessShare: CGFloat = 0.1
    /// How far the value inside the ring may shrink to fit it.
    static let minimumLabelScale: CGFloat = 0.6

    /// The ring's width at `size` and the default text size.
    static func baseSide(_ size: ControlSize) -> CGFloat {
        switch size {
        case .mini: 32
        case .small: 40
        case .regular: 52
        case .large: 64
        case .extraLarge: 80
        @unknown default: 52
        }
    }

    /// The ring's width at `size`, while text is drawn at `textScale` times its default size, in whole points: grown
    /// with larger text, up to ``maximumGrowth``, and kept for smaller text.
    static func side(_ size: ControlSize, textScale: CGFloat) -> CGFloat {
        let growth = textScale.isFinite ? min(max(textScale, 1), maximumGrowth) : 1
        return (baseSide(size) * growth).rounded()
    }
}

/// The part of a ring from the top, clockwise, to `fraction` of the way round, as a filled shape a tenth as thick as
/// it's wide, with round ends.
struct RingArc: Shape {
    /// How far round the arc goes, from 0 to 1.
    var fraction: Double

    nonisolated var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    nonisolated func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let thickness = side * RingGaugeMetrics.thicknessShare
        let radius = (side - thickness) / 2
        guard fraction > 0, radius > 0 else { return Path() }
        var arc = Path()
        arc.addArc(
            center: CGPoint(x: rect.midX, y: rect.midY),
            radius: radius,
            startAngle: .degrees(-90),
            endAngle: .degrees(-90 + 360 * min(fraction, 1)),
            clockwise: false
        )
        return arc.strokedPath(StrokeStyle(lineWidth: thickness, lineCap: .round))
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
