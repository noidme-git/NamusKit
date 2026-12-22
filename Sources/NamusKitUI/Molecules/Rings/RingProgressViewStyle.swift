import SwiftUI

/// A progress view drawn as a ring: how far a task has gone, such as a photo sending or a file downloading, filling
/// clockwise from the top, or a quarter arc turning while the task can't say how far it's gone.
///
/// Determinate, the ring fills to the progress view's value and never shows less than a short arc, so a task that has
/// only started still shows. It eases to each new value in the theme's motion, unless the value changes in an animation
/// of its own, which it follows: a value set in `withAnimation(_:_:)`, as a hold's progress is, moves as that animation
/// says. Indeterminate, a quarter of the ring turns once a second, drawn no more often than the theme's clock-driven
/// views are; where motion is reduced, by Reduce Motion or the theme, it stands still as eight short dashes evenly
/// round the ring, which no value draws, so it's never taken for a quarter done. The whole ring is the palette's
/// neutral fill and the arc the tone's text colour, which stands out at 3:1 or more on every surface; disabled, as
/// `.disabled(true)` makes it, the arc takes the kit's disabled colour. On a tone's fill, such as a screen in the
/// brand's colour, `.ring(onFill:)` draws the arc and the labels in the colour that reads on that fill, over a whole
/// track in the same colour, faint enough that the arc stands out from it at 3:1, or 4.5:1 with Increase Contrast;
/// disabled, the arc fades to the theme's disabled opacity. It's as wide as a ``RingGaugeStyle`` ring, by
/// the control size and the theme's density, and grows with Dynamic Type up to half as large again. The progress view's
/// label sits below it, in the theme's footnote type, and its current value's label inside it, shrinking to fit or not
/// shown where it can't. The label's words meet the ring's bottom, so it keeps room below them for the marks
/// Devanagari, Tamil and Telugu draw past a line's box, as ``TextMarkRoom`` keeps.
///
/// ```swift
/// ProgressView(value: upload.fractionCompleted) {
///     Text("Sending photo")
/// }
/// .progressViewStyle(.ring)
///
/// ProgressView()
///     .progressViewStyle(.ring(tone: .success))
///     .controlSize(.small)
///
/// ProgressView(value: launch.fractionCompleted) {
///     Text("Starting")
/// }
/// .progressViewStyle(.ring(onFill: .accent))
/// ```
///
/// VoiceOver reads it as one element: its label, then how far it's gone as a whole percentage, rounded down so it says
/// "100 percent" only when the task is done, or "In progress" while it can't say; it reports that the value changes
/// often, and reads it again when people ask. It doesn't read the current value's label. It writes nothing to the
/// log; the task's owner writes its progress.
///
/// Use it for a task's progress. For a value that isn't a task, such as how complete a profile is, use a gauge with
/// ``RingGaugeStyle``; for several items, such as updates seen and not, ``SegmentedRing``.
///
/// - Made of: the kit's ring renderer, in the track's colours, the current value's label inside, and the label below
///   in a text role, with ``TextMarkRoom`` below it.
/// - Used by: ``HoldToConfirmButton``'s ring; ``Turntable`` while its frames load; ``ShutterButton``'s recording,
///   round the button; ``SwipeActionBar``'s
///   timed effects, round their buttons; ``ActionTile``'s progress, round its symbol; ``SearchField``,
///   ``MediaControls``, ``MediaGrid`` while it loads more, ``PagedFeedTemplate``, through the playback button its
///   pause shares, ``TransferOverlay`` and ``VoiceClipPlayer``; how long is left of a hold, beside
///   `holdAction(duration:progress:label:perform:)`; and an app's photo and file transfers.
public struct RingProgressViewStyle: ProgressViewStyle {
    private let tone: Tone
    /// Whether the ring is drawn on the tone's fill, rather than on the theme's surfaces.
    private let isOnFill: Bool
    /// The ring's width where the kit's control it rings gives it, so it fits that control at every text size; nil
    /// takes the width from the control size, the theme's density and the text size.
    let side: CGFloat?

    /// Creates the style.
    ///
    /// - Parameter tone: The colour of the arc: the accent by default.
    public init(tone: Tone = .accent) {
        self.init(tone: tone, side: nil)
    }

    /// A ring in `tone` exactly `side` wide, where it's drawn round one of the kit's controls, which works out that
    /// width from its own size; nil, from the control size, as the public style does. On `tone`'s fill where
    /// `isOnFill`; on the theme's surfaces by default.
    init(tone: Tone, side: CGFloat?, isOnFill: Bool = false) {
        self.tone = tone
        self.side = side
        self.isOnFill = isOnFill
    }

    /// Draws the progress view.
    public func makeBody(configuration: Configuration) -> some View {
        RingProgress(configuration: configuration, tone: tone, isOnFill: isOnFill, fixedSide: side)
    }
}

extension ProgressViewStyle where Self == RingProgressViewStyle {
    /// A ring that fills with a task's progress, in the accent.
    public static var ring: RingProgressViewStyle {
        RingProgressViewStyle()
    }

    /// A ring that fills with a task's progress, in `tone`.
    public static func ring(tone: Tone) -> RingProgressViewStyle {
        RingProgressViewStyle(tone: tone)
    }

    /// A ring that fills with a task's progress on `tone`'s fill, such as a screen in the brand's colour: its arc and
    /// its labels in the colour that reads on that fill, over a faint whole track in the same colour.
    public static func ring(onFill tone: Tone) -> RingProgressViewStyle {
        RingProgressViewStyle(tone: tone, side: nil, isOnFill: true)
    }
}

/// A progress ring, drawn by the kit's ring renderer, its value inside, and its label below.
private struct RingProgress: View {
    let configuration: ProgressViewStyleConfiguration
    let tone: Tone
    let isOnFill: Bool
    let fixedSide: CGFloat?

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize
    @TextScale(relativeTo: .caption) private var textScale

    var body: some View {
        let side = RingProgressLook.side(fixedSide, controlSize: controlSize, sizes: theme.sizes, textScale: textScale)
        let fraction = configuration.fractionCompleted
        let motion = theme.motion
        let colors = RingProgressLook.Colors(tone: tone, isOnFill: isOnFill, isEnabled: isEnabled, in: theme)
        // On a fill, the words take the ring's colour for them; on a surface, each its look's own.
        let wordColoring: TextLook.Coloring? = colors.words == nil ? nil : .inherited
        let schedule = AnimationTimelineSchedule(
            minimumInterval: Theme.MotionStyle.frameInterval,
            paused: !RingProgressLook.isTurning(fraction: fraction, motion: motion)
        )
        VStack(spacing: theme.spacing.xSmall) {
            TimelineView(schedule) { context in
                let spans = RingProgressLook.spans(fraction: fraction, at: context.date, motion: motion)
                ZStack {
                    RingRenderer(track: colors.track, arcs: spans.map { span in
                        RingRenderer.Arc(start: span.lowerBound, end: span.upperBound, color: colors.arc)
                    })
                    if let currentValueLabel = configuration.currentValueLabel {
                        RingValueLabel(side: side, label: currentValueLabel, coloring: wordColoring ?? .primary)
                    }
                }
            }
            .frame(width: side, height: side)
            .transaction(value: fraction) { transaction in
                transaction.animation = RingProgressLook.animation(for: transaction, motion: motion)
            }
            if let label = configuration.label {
                label
                    .textLook(TextLook(.footnote, coloring: wordColoring))
                    .textMarkRoom(.bottom)
            }
        }
        .foregroundStyle(orInherited: colors.words)
        .viewAccessibility(RingProgressLook.accessibility(fraction: fraction))
    }
}

/// What a progress ring draws and what VoiceOver reads of it.
enum RingProgressLook {
    /// The shortest arc a determinate ring shows, in turns, so a task that has only started still shows.
    static let minimumVisibleShare = 0.02
    /// How much of the ring an indeterminate arc covers: a quarter.
    static let indeterminateShare = 0.25
    /// How long an indeterminate arc takes to turn once, in seconds.
    static let turnDuration: TimeInterval = 1
    /// How many dashes a still indeterminate ring shows, evenly round it, where motion is reduced.
    static let stillDashCount = 8
    /// How opaque a ring on a tone's fill draws its whole track, in the colour that reads on that fill: faint enough
    /// that the arc, in that colour, stands out from it at 3:1, or 4.5:1 with Increase Contrast, on every fill.
    static let onFillTrackOpacity = 0.15

    /// The colours a progress ring draws in.
    struct Colors {
        /// The whole track's.
        let track: Color
        /// The arc's.
        let arc: Color
        /// The words', on a tone's fill; nil on the theme's surfaces, where each takes its text look's own.
        let words: Color?

        /// The colours of a ring in `tone`: on the theme's surfaces, the neutral fill's track and the track's arc,
        /// in the kit's disabled colour while disabled; on `tone`'s fill where `isOnFill`, the arc and the words in
        /// the colour that reads on it, the arc faded to `theme`'s disabled opacity while disabled, over a track in
        /// the same colour at ``RingProgressLook/onFillTrackOpacity``.
        init(tone: Tone, isOnFill: Bool, isEnabled: Bool, in theme: ResolvedTheme) {
            let palette = theme.palette
            guard isOnFill else {
                track = palette.fill
                arc = TrackLook.fill(tone: tone, isEnabled: isEnabled, in: palette)
                words = nil
                return
            }
            let onFill = palette[tone].onFill
            track = onFill.opacity(RingProgressLook.onFillTrackOpacity)
            arc = isEnabled ? onFill : onFill.opacity(theme.opacities.disabled)
            words = onFill
        }
    }

    /// How a change of the ring's value moves, given the change's own `transaction`: in its own animation where it has
    /// one, so a value that moves on a clock, as a hold's does, is followed at its pace rather than eased; not at all
    /// where it turns animations off; else in the theme's standard motion.
    static func animation(for transaction: Transaction, motion: Theme.MotionStyle) -> Animation? {
        guard transaction.animation == nil else { return transaction.animation }
        return transaction.disablesAnimations ? nil : motion.animation(.standard)
    }

    /// Whether the ring turns: only while it can't say how far its task has gone, and only where motion isn't
    /// reduced.
    static func isTurning(fraction: Double?, motion: Theme.MotionStyle) -> Bool {
        fraction == nil && motion != .reduced
    }

    /// Where the arcs run at `date`, in turns clockwise from the top: one from the top to `fraction`, kept within 0
    /// and 1 and never shorter than ``minimumVisibleShare``; or, without a fraction, a quarter turning once a
    /// ``turnDuration``. Where motion is reduced, a ring without a fraction stands still as ``stillDashCount`` dashes,
    /// each half its share of the ring, evenly round it from the top: a picture no value draws, since a value is one
    /// arc from the top, so a still ring that can't say how far it's gone is never read as a quarter done.
    static func spans(fraction: Double?, at date: Date, motion: Theme.MotionStyle) -> [ClosedRange<Double>] {
        if let fraction {
            return [0...max(TrackLook.share(fraction), minimumVisibleShare)]
        }
        guard isTurning(fraction: nil, motion: motion) else {
            let share = 1 / Double(stillDashCount)
            return (0..<stillDashCount).map { index in
                let start = Double(index) * share
                return start...(start + share / 2)
            }
        }
        let start = turn(at: date)
        return [start...(start + indeterminateShare)]
    }

    /// The ring's width: `fixedSide` where the control it rings gives one, never below zero; else a ring's of
    /// `controlSize` in `sizes`, while text is drawn at `textScale` times its default size.
    static func side(
        _ fixedSide: CGFloat?,
        controlSize: ControlSize,
        sizes: Theme.Sizes,
        textScale: CGFloat
    ) -> CGFloat {
        fixedSide.map(TokenSafety.length) ?? RingMetrics.side(controlSize, sizes: sizes, textScale: textScale)
    }

    /// How far round an indeterminate arc has turned at `date`, from 0 at the top to just under 1.
    static func turn(at date: Date) -> Double {
        let turn = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: turnDuration) / turnDuration
        return turn < 0 ? turn + 1 : turn
    }

    /// What VoiceOver reads of the ring: one element, read by the progress view's label, the current value's label
    /// left to the eye, then its value, a whole percentage, rounded down, or "In progress" without a fraction; and that
    /// the value changes often.
    static func accessibility(fraction: Double?) -> ViewAccessibility {
        ViewAccessibility(
            element: .combined,
            value: fraction.map(PercentReading.spokenValue) ?? InProgressAnnouncement.value,
            traits: .updatesFrequently
        )
    }
}

#Preview("Ring progress") {
    ThemesPreview {
        ProgressView(value: 0) {
            Text(verbatim: "Starting")
        }
        .progressViewStyle(.ring)
        ProgressView(value: 0.4) {
            Text(verbatim: "Sending")
        } currentValueLabel: {
            Text(verbatim: "40%")
        }
        .progressViewStyle(.ring)
        ProgressView(value: 1) {
            Text(verbatim: "Sent")
        }
        .progressViewStyle(.ring(tone: .success))
        ProgressView()
            .progressViewStyle(.ring)
        ProgressView(value: 0.6)
            .progressViewStyle(.ring)
            .disabled(true)
        OnFillRingPreview()
    }
}

/// A ring on the accent's fill, as a screen in the brand's colour shows it.
private struct OnFillRingPreview: View {
    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        ProgressView(value: 0.3) {
            Text(verbatim: "Starting")
        }
        .progressViewStyle(.ring(onFill: .accent))
        .padding(theme.spacing.medium)
        .background(theme.palette.accent.fill)
    }
}
