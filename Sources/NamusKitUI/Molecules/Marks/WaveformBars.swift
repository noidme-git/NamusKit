import SwiftUI

/// A clip's loudness as a row of bars, filled in the accent up to how much of it has played, or the levels of a
/// recording as they arrive.
///
/// The bars fill the width they're given, each the loudness of its stretch of the clip, so any number of levels
/// draws as many bars as fit. A silent stretch still shows as a dot, so the clip's length shows. A recording shows
/// its latest levels, one bar each, arriving at the trailing edge. The bars run from the leading edge, so they mirror
/// in right-to-left layouts with the player's slider.
///
/// ```swift
/// WaveformBars(levels: clip.levels, progress: player.progress)
/// WaveformBars(liveLevels: recorder.levels)
/// ```
///
/// - States: played bars in the accent's colour and the rest in the palette's colour for marks; with Differentiate
///   Without Color the bars not yet played are outlines, so how much has played shows by shape as well as colour.
/// - Sizes: the bars' width and the gaps between them come from the theme's density, their height grows with the
///   text up to twice its size, and their ends are round where the theme's controls are capsules.
///
/// VoiceOver skips the bars: the player they sit in is the element, and says how long the clip is and where it's
/// at. Don't use it as the only control for moving through a clip; the player scrubs. Nothing in it moves on its
/// own, so Reduce Motion changes nothing, and it writes nothing to the log.
///
/// - Made of: bars on one canvas, in the accent's colour and the palette's colour for marks, sized by the theme's
///   density and shaped by its corners.
/// - Used by: ``RecordingBar``, ``VoiceClipPlayer``, ``VoiceSearchOverlay``'s levels, and an app's own voice clip
///   players and recorders.
public struct WaveformBars: View {
    private let levels: [Double]
    private let progress: Double
    private let isLive: Bool

    /// Creates the bars of a clip.
    ///
    /// - Parameters:
    ///   - levels: The clip's loudness over its length, each from 0 (silent) to 1 (loudest), in any number.
    ///   - progress: How much of the clip has played, from 0 to 1; outside that it's kept inside it, and a progress
    ///     that isn't a number is none.
    public init(levels: [Double], progress: Double = 0) {
        self.levels = levels
        self.progress = progress.shownFraction ?? 0
        isLive = false
    }

    /// Creates the bars of a recording: its latest levels, one bar each, arriving at the trailing edge.
    ///
    /// - Parameter liveLevels: The loudness so far, oldest first, each from 0 to 1.
    public init(liveLevels: [Double]) {
        levels = liveLevels
        progress = 1
        isLive = true
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.displayScale) private var displayScale
    @TextScale(relativeTo: .body) private var textScale

    /// The bars.
    public var body: some View {
        let metrics = WaveformMetrics(spacing: theme.spacing, textScale: textScale)
        let look = WaveformLook(
            palette: theme.palette,
            outlinesUnplayed: theme.differentiatesWithoutColor,
            outlineWidth: max(theme.borders.interactive, .thin).points(displayScale: displayScale)
        )
        let corners = theme.corners
        let (levels, progress, isLive) = (levels, progress, isLive)
        Canvas { context, size in
            let bars = WaveformLevels.bars(levels, count: metrics.barCount(in: size.width), isLive: isLive)
            for bar in bars {
                let rect = metrics.rect(of: bar, height: size.height)
                let shape = WaveformMetrics.barShape(width: metrics.barWidth, corners: corners).path(in: rect)
                if bar.isPlayed(at: progress) {
                    context.fill(shape, with: .color(look.played))
                } else if look.outlinesUnplayed {
                    context.stroke(shape, with: .color(look.unplayed), lineWidth: look.outlineWidth)
                } else {
                    context.fill(shape, with: .color(look.unplayed))
                }
            }
        }
        .frame(height: metrics.height)
        .frame(maxWidth: .infinity)
        .flipsForRightToLeftLayoutDirection(true)
        .viewAccessibility(Self.accessibility)
    }

    /// What VoiceOver reads: nothing, since the player the bars sit in is the element.
    static let accessibility = ViewAccessibility.hidden
}

/// The colours of the bars, and whether the ones not yet played are outlines. From any palette: the view reads it
/// from a `Palette<Color>`, and the tests check it on a `Palette<SRGBColor>`.
struct WaveformLook<Value> {
    /// The played bars: the accent's colour for marks and text, which reads on every surface.
    let played: Value
    /// The bars not yet played: the palette's colour for marks.
    let unplayed: Value
    /// Whether the bars not yet played are drawn as outlines, so played and not played differ by shape.
    let outlinesUnplayed: Bool
    /// The width of those outlines, in points.
    let outlineWidth: CGFloat

    /// The look in `palette`, outlining the bars not yet played when `outlinesUnplayed`.
    init(palette: Palette<Value>, outlinesUnplayed: Bool, outlineWidth: CGFloat) {
        played = palette.accent.text
        unplayed = palette.icon
        self.outlinesUnplayed = outlinesUnplayed
        self.outlineWidth = outlineWidth
    }
}

/// One bar: where it sits among the bars that fit, and its loudness.
struct WaveformBar: Hashable {
    /// Its place among the slots, from 0 at the leading edge.
    let slot: Int
    /// How many slots fit across.
    let slotCount: Int
    /// Its loudness, from 0 to 1.
    let level: Double

    /// Whether it has played at `progress`: its middle is at or before the played share.
    func isPlayed(at progress: Double) -> Bool {
        (Double(slot) + 0.5) / Double(max(slotCount, 1)) <= progress
    }
}

/// How levels become bars: pure maths, with no drawing.
enum WaveformLevels {
    /// The bars of `levels` in `count` slots: a clip's levels resampled to the slots, each the loudest level of its
    /// stretch; a recording's latest levels, one a slot, at the trailing end. Levels are kept inside 0...1 by the
    /// kit's one fraction rule, and levels that aren't numbers are silent.
    static func bars(_ levels: [Double], count: Int, isLive: Bool) -> [WaveformBar] {
        let count = max(count, 0)
        let clean = levels.map { $0.shownFraction ?? 0 }
        guard count > 0 else { return [] }
        if isLive {
            let latest = clean.suffix(count)
            let first = count - latest.count
            return latest.enumerated().map { WaveformBar(slot: first + $0.offset, slotCount: count, level: $0.element) }
        }
        return (0..<count).map { slot in
            guard !clean.isEmpty else { return WaveformBar(slot: slot, slotCount: count, level: 0) }
            let start = slot * clean.count / count
            let end = max((slot + 1) * clean.count / count, start + 1)
            return WaveformBar(slot: slot, slotCount: count, level: clean[start..<end].max() ?? 0)
        }
    }
}

/// The sizes of the bars: their width, the gaps and the height, from the theme's density and the text size.
struct WaveformMetrics {
    /// A bar's width, as a share of the theme's extra-small space.
    static let barWidthToSpacing: CGFloat = 0.75
    /// The bars' height, as a multiple of body text's size.
    static let heightToTextSize: CGFloat = 1.6
    /// How far the bars grow with the text: up to twice their height, as icon buttons and dots do.
    static let growth = DynamicTypeGrowth.twice

    /// A bar's width, in points.
    let barWidth: CGFloat
    /// The gap between bars, in points.
    let gap: CGFloat
    /// The height of the tallest bar, in points.
    let height: CGFloat

    /// The sizes at the theme's `spacing`, with text drawn at `textScale` times its default size.
    init(spacing: Spacing, textScale: CGFloat) {
        barWidth = spacing.xSmall * Self.barWidthToSpacing
        gap = spacing.xxSmall
        height = Self.growth.scaled(Typography.pointSize(of: .body) * Self.heightToTextSize, textScale: textScale)
    }

    /// How many bars fit across `width`: at least one.
    func barCount(in width: CGFloat) -> Int {
        max(Int((width + gap) / (barWidth + gap)), 1)
    }

    /// Where `bar` is drawn in a row `height` points tall: in its slot, centred down the row, as tall as its level,
    /// and never shorter than it's wide, so a silent stretch is a dot.
    func rect(of bar: WaveformBar, height: CGFloat) -> CGRect {
        let barHeight = max(barWidth, height * bar.level)
        return CGRect(
            x: CGFloat(bar.slot) * (barWidth + gap),
            y: (height - barHeight) / 2,
            width: barWidth,
            height: barHeight
        )
    }

    /// A bar's shape: round ends where the theme's controls are capsules, else the theme's small corners, at most
    /// half the bar's width.
    static func barShape(width: CGFloat, corners: Theme.Corners) -> SurfaceShape {
        corners.controls == .capsule ? .capsule : .roundedRectangle(radius: min(corners.small, width / 2))
    }
}

#Preview("Waveform bars") {
    ThemesPreview {
        VStack {
            WaveformBars(levels: (0..<60).map { abs(sin(Double($0) / 4)) }, progress: 0.4)
            WaveformBars(levels: (0..<60).map { abs(sin(Double($0) / 4)) }, progress: 0.4)
                .forcingAccessibility(.differentiatesWithoutColor)
            WaveformBars(liveLevels: (0..<12).map { Double($0 % 5) / 4 })
        }
        .frame(width: 200)
    }
}
