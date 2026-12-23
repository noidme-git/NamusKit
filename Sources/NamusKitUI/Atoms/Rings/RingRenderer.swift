import SwiftUI

/// The kit's one drawing of a ring: arcs round a circle, over a track all the way round, as a ring gauge, a progress
/// ring and a segmented ring draw it. Each of them says what to draw, as arcs and colours; only this file says how.
///
/// A ring runs clockwise from the top in every layout direction, as a clock does: only what runs from one side to the
/// other mirrors in right-to-left languages. It has no element of its own for VoiceOver; the view that draws it says
/// what it means.
///
/// ```swift
/// RingRenderer(track: theme.palette.fill, arcs: [RingRenderer.Arc(start: 0, end: 0.4, color: tint)])
///     .frame(width: side, height: side)
/// ```
struct RingRenderer: View {
    /// One arc to draw over the track.
    struct Arc: Hashable {
        /// Where it starts, in turns clockwise from the top.
        var start: Double
        /// Where it ends, in turns clockwise from the top; at most a whole turn past ``start``.
        var end: Double
        /// Its colour.
        var color: Color
        /// How thick it is.
        var thickness: RingThickness = .standard
    }

    /// The colour of the track all the way round, or nil for none.
    let track: Color?
    /// How thick the track is.
    var trackThickness: RingThickness = .standard
    /// The arcs over the track, in the order they're drawn.
    let arcs: [Arc]
    /// Whether the arcs' ends are round, as a gauge's and a progress ring's are, or flat, as a segmented ring's are so
    /// its gaps stay as wide as they're drawn.
    var hasRoundEnds = true

    var body: some View {
        ZStack {
            if let track {
                RingArc(start: 0, end: 1, thickness: trackThickness, hasRoundEnds: false)
                    .fill(track)
            }
            ForEach(arcs.indices, id: \.self) { index in
                let arc = arcs[index]
                RingArc(start: arc.start, end: arc.end, thickness: arc.thickness, hasRoundEnds: hasRoundEnds)
                    .fill(arc.color)
            }
        }
    }
}

/// The proportions the kit's rings share, whose width the theme's sizes give (``Theme/Sizes/ringDiameter(_:)``).
enum RingMetrics {
    /// How far a ring grows with Dynamic Type: with the text, up to half as large again.
    static let growth = DynamicTypeGrowth.halfAgain
    /// A ring's thickness, as a share of its width, unless it takes a thickness of its own.
    static let thicknessShare: CGFloat = 0.1
    /// How far a value shown inside a ring may shrink to fit it.
    static let minimumLabelScale: CGFloat = 0.6

    /// The width of a ring of `size` in `sizes`, while text is drawn at `textScale` times its default size.
    static func side(_ size: ControlSize, sizes: Theme.Sizes, textScale: CGFloat) -> CGFloat {
        growth.scaled(sizes.ringDiameter(size), textScale: textScale)
    }

    /// The width of a ring of the standard thickness whose inside clears a round control `diameter` wide by `gap` all
    /// round: the control, the gap on each side, then the ring's thickness on each side.
    static func side(enclosing diameter: CGFloat, gap: CGFloat) -> CGFloat {
        (TokenSafety.length(diameter) + 2 * TokenSafety.length(gap)) / (1 - 2 * thicknessShare)
    }

    /// The side of the square a value fits in, inside a ring `side` wide: the largest square inside the ring's inner
    /// circle, which is the ring's width less its thickness on each side.
    static func labelSide(_ side: CGFloat) -> CGFloat {
        max(side * (1 - 2 * thicknessShare), 0) / 2.squareRoot()
    }
}

/// How thick a ring's arcs are: a share of the ring's width, so it keeps its proportions at every size, or a width
/// the theme gives, such as one of its edges.
enum RingThickness: Hashable {
    /// This share of the ring's width.
    case share(CGFloat)
    /// This many points, whatever the ring's width.
    case points(CGFloat)

    /// A tenth of the ring's width: a gauge's and a progress ring's.
    static let standard = RingThickness.share(RingMetrics.thicknessShare)

    /// The thickness in points of a ring `side` wide, never more than half of it.
    func points(side: CGFloat) -> CGFloat {
        let points = switch self {
        case .share(let share): side * share
        case .points(let points): points
        }
        return min(max(points, 0), max(side, 0) / 2)
    }
}

/// One arc of a ring, as a filled shape: from `start` to `end`, in turns clockwise from the top, as thick as its
/// thickness says, inside the largest circle the rectangle holds.
struct RingArc: Shape {
    /// Where the arc starts, in turns clockwise from the top.
    var start: Double
    /// Where it ends; at most a whole turn past ``start`` is drawn.
    var end: Double
    /// How thick it is.
    var thickness: RingThickness = .standard
    /// Whether its ends are round.
    var hasRoundEnds = true

    nonisolated var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(start, end) }
        set {
            start = newValue.first
            end = newValue.second
        }
    }

    nonisolated func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let lineWidth = thickness.points(side: side)
        let radius = (side - lineWidth) / 2
        guard start.isFinite, end.isFinite, end > start, radius > 0, lineWidth > 0 else { return Path() }
        var arc = Path()
        arc.addArc(
            center: CGPoint(x: rect.midX, y: rect.midY),
            radius: radius,
            startAngle: .degrees(-90 + 360 * start),
            endAngle: .degrees(-90 + 360 * min(end, start + 1)),
            clockwise: false
        )
        return arc.strokedPath(StrokeStyle(lineWidth: lineWidth, lineCap: hasRoundEnds ? .round : .butt))
    }
}

/// A value shown inside a ring, such as "60%": in the caption type, shrinking to fit the square inside the ring as far
/// as ``RingMetrics/minimumLabelScale`` of its size, and not shown where it can't fit even then. VoiceOver skips it:
/// the ring's element reads its value, so a ring whose element joins its parts' labels, as a progress ring's does,
/// doesn't read the value twice.
struct RingValueLabel<Label: View>: View {
    /// The width of the ring it sits in.
    let side: CGFloat
    /// The value's words.
    let label: Label
    /// Their colour: the palette's main text colour by default, or the colour of what the ring is drawn on, as a
    /// progress ring on a tone's fill sets it.
    var coloring: TextLook.Coloring = .primary

    /// What VoiceOver hears of the value inside a ring: nothing, since the ring's element reads its value.
    nonisolated static var accessibility: ViewAccessibility {
        .hidden
    }

    var body: some View {
        let labelSide = RingMetrics.labelSide(side)
        ViewThatFits {
            ShrinkingLayout(minimumScale: RingMetrics.minimumLabelScale) {
                label
                    .textLook(TextLook(.label, textStyle: .caption, usesMonospacedDigits: true, coloring: coloring))
                    .lineLimit(1)
                    .minimumScaleFactor(RingMetrics.minimumLabelScale)
            }
            // Nothing, where the label can't fit; VoiceOver still reads the value.
            Color.clear.frame(width: 0, height: 0)
        }
        .frame(width: labelSide, height: labelSide)
        .viewAccessibility(Self.accessibility)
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
