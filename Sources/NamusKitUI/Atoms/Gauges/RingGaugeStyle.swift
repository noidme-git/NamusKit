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
/// - Made of: a ring filled to the value in the track's colours, the value's label inside, and the label below in a
///   text role.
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

/// A ring gauge's ring, its value inside, and its label below.
private struct RingGauge: View {
    let configuration: GaugeStyleConfiguration
    let tone: Tone

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize
    @ScaledMetric(relativeTo: .caption) private var textScale: CGFloat = 100

    var body: some View {
        let side = RingGaugeMetrics.growth.scaled(theme.density.gaugeDiameter(controlSize), textScale: textScale / 100)
        VStack(spacing: theme.spacing.xSmall) {
            ZStack {
                RingArc(fraction: 1)
                    .fill(theme.palette.fill)
                RingArc(fraction: GaugeLook.fraction(configuration.value))
                    .fill(TrackLook.fill(tone: tone, isEnabled: isEnabled, in: theme.palette))
                if let currentValueLabel = configuration.currentValueLabel {
                    ViewThatFits {
                        ShrinkingLayout(minimumScale: RingGaugeMetrics.minimumLabelScale) {
                            currentValueLabel
                                .textLook(TextLook(.caption, weight: .semibold, usesMonospacedDigits: true))
                                .lineLimit(1)
                                .minimumScaleFactor(RingGaugeMetrics.minimumLabelScale)
                        }
                        // Nothing, where the label can't fit; VoiceOver still reads the value.
                        Color.clear.frame(width: 0, height: 0)
                    }
                    .frame(width: RingGaugeMetrics.labelSide(side), height: RingGaugeMetrics.labelSide(side))
                }
            }
            .frame(width: side, height: side)
            configuration.label
                .textRole(.footnote)
        }
        .gaugeAccessibility(configuration)
    }
}

/// The proportions of a ring gauge, whose width the theme's density gives (``Theme/Density/gaugeDiameter(_:)``).
enum RingGaugeMetrics {
    /// How far the ring grows with Dynamic Type: with the text, up to half as large again.
    static let growth = DynamicTypeGrowth.halfAgain
    /// The ring's thickness, as a share of its width.
    static let thicknessShare: CGFloat = 0.1
    /// How far the value inside the ring may shrink to fit it.
    static let minimumLabelScale: CGFloat = 0.6

    /// The side of the square the value's label fits in, inside a ring `side` wide: the largest square inside the
    /// ring's inner circle, which is the ring's width less its thickness on each side.
    static func labelSide(_ side: CGFloat) -> CGFloat {
        max(side * (1 - 2 * thicknessShare), 0) / 2.squareRoot()
    }
}

/// Lays out one view that shrinks itself to fit, as far as `minimumScale` of its size, as a `Text` with that minimum
/// scale factor does: its ideal size is reported at that scale, so a `ViewThatFits` takes it wherever it fits once
/// shrunk, and it's given the space it's placed in.
private struct ShrinkingLayout: Layout {
    let minimumScale: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let subview = subviews.first else { return .zero }
        let size = subview.sizeThatFits(proposal)
        return CGSize(
            width: proposal.width == nil ? size.width * minimumScale : size.width,
            height: proposal.height == nil ? size.height * minimumScale : size.height
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let centre = CGPoint(x: bounds.midX, y: bounds.midY)
        subviews.first?.place(at: centre, anchor: .center, proposal: ProposedViewSize(bounds.size))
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
