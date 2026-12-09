import SwiftUI

/// Three dots that brighten and rise in turn, while someone is writing: the mark inside a typing bubble.
///
/// The dots take turns from the leading edge, at the pace of the theme's motion, slower where it's calm and quicker
/// where it's lively, all on one clock, so every typing mark on a screen moves together. Where motion is reduced, by
/// Reduce Motion or by the theme, they stand still and fully bright. They're the palette's colour for marks, and grow
/// with the text up to twice their size.
///
/// The dots are the size of an ``IndicatorDot`` but not three of them: together they carry one meaning, they're
/// drawn as one canvas and move on one clock, and they're filled in the colour for marks at a brightness that
/// changes, which no indicator dot draws (an active one is filled in a tone, an inactive one is a ring).
///
/// ```swift
/// TypingDots()
///     .padding(theme.spacing.medium)
///     .surface(.incomingBubble, in: BubbleShape(side: .leading, run: .alone, corners: theme.corners))
///     .accessibilityElement()
///     .accessibilityLabel(Text("Ada is typing"))
/// ```
///
/// VoiceOver skips the dots: the view around them says who is typing. Don't show them when nobody is; the app knows
/// when someone stops. They only draw, and write nothing to the log.
///
/// - Made of: three dots on one canvas, in the palette's colour for marks, moved by the theme's pulse.
/// - Used by: an app's typing bubbles, on a ``BubbleShape``.
public struct TypingDots: View {
    /// Creates the dots.
    public init() {}

    @Environment(\.resolvedTheme) private var theme
    @ScaledMetric(relativeTo: .body) private var textScale: CGFloat = 100

    /// The dots.
    public var body: some View {
        let pulse = theme.motion.pulse
        let metrics = TypingDotsMetrics(spacing: theme.spacing, textScale: textScale / 100)
        let color = theme.palette.icon
        let schedule = AnimationTimelineSchedule(
            minimumInterval: Theme.MotionStyle.Pulse.frameInterval,
            paused: pulse == nil
        )
        TimelineView(schedule) { context in
            TypingDotsCanvas(dots: TypingDotsLook.dots(at: context.date, pulse: pulse), metrics: metrics, color: color)
        }
        .viewAccessibility(Self.accessibility)
    }

    /// What VoiceOver reads: nothing, since the view around the dots says who is typing.
    static let accessibility = ViewAccessibility.hidden
}

/// The dots at one moment, the first at the leading edge, so they take turns from it in either direction.
struct TypingDotsCanvas: View {
    /// Each dot's brightness and height, first to last.
    let dots: [TypingDotsLook.Dot]
    /// Their sizes.
    let metrics: TypingDotsMetrics
    /// Their colour.
    let color: Color

    var body: some View {
        let (dots, metrics, color) = (dots, metrics, color)
        Canvas { canvas, _ in
            for (index, dot) in dots.enumerated() {
                let circle = Path(ellipseIn: metrics.rect(of: index, rise: dot.rise))
                canvas.fill(circle, with: .color(color.opacity(dot.opacity)))
            }
        }
        .frame(width: metrics.width, height: metrics.height)
        .flipsForRightToLeftLayoutDirection(true)
    }
}

/// How bright and how high each dot is at a moment.
enum TypingDotsLook {
    /// The number of dots.
    static let count = 3

    /// One dot at one moment.
    struct Dot: Hashable {
        /// Its opacity, from the pulse's lowest to fully opaque.
        let opacity: Double
        /// How far it has risen, from 0 (resting) to 1 (highest), as it brightens.
        let rise: Double
    }

    /// The dots at `date`, each a third of a pulse behind the one before it; still and fully bright without a pulse,
    /// where motion is reduced.
    static func dots(at date: Date, pulse: Theme.MotionStyle.Pulse?) -> [Dot] {
        (0..<count).map { index in
            guard let pulse, pulse.minimumOpacity < 1 else { return Dot(opacity: 1, rise: 0) }
            let behind = pulse.period * Double(index) / Double(count)
            let opacity = pulse.opacity(at: date.addingTimeInterval(-behind))
            return Dot(opacity: opacity, rise: (opacity - pulse.minimumOpacity) / (1 - pulse.minimumOpacity))
        }
    }
}

/// The dots' sizes: their diameter, the gaps between them and how far they rise, from the theme's spacing.
struct TypingDotsMetrics {
    /// A dot's diameter, in points: an indicator dot's, growing with the text up to twice its size.
    let diameter: CGFloat
    /// The gap between dots: the theme's extra-small space.
    let gap: CGFloat
    /// How far a dot rises at its highest: the theme's smallest space.
    let rise: CGFloat

    /// The sizes at the theme's `spacing`, with text drawn at `textScale` times its default size.
    init(spacing: Spacing, textScale: CGFloat) {
        diameter = IndicatorDotMetrics.diameter(.regular, textScale: textScale)
        gap = spacing.xSmall
        rise = spacing.xxSmall
    }

    /// The width of the three dots and their gaps.
    var width: CGFloat {
        CGFloat(TypingDotsLook.count) * diameter + CGFloat(TypingDotsLook.count - 1) * gap
    }

    /// The height of a dot and the room it rises into.
    var height: CGFloat {
        diameter + rise
    }

    /// Where the dot at `index` is drawn, risen by `rise`, from 0 to 1.
    func rect(of index: Int, rise share: Double) -> CGRect {
        CGRect(
            x: CGFloat(index) * (diameter + gap),
            y: rise * (1 - CGFloat(share)),
            width: diameter,
            height: diameter
        )
    }
}

#Preview("Typing dots") {
    ThemesPreview {
        TypingDots()
        TypingDots()
            .environment(\._accessibilityReduceMotion, true)
    }
}
