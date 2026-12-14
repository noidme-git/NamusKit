import SwiftUI

/// The outline of a message bubble: rounded, with a tail at the top of its author's side on the first item of a run,
/// and tighter corners on that side where it meets the items before and after it in the run.
///
/// Use it as the shape of a bubble's surface, so the theme decides its colour and edge, and pad the content by
/// ``tailWidth`` on the author's side. The shape keeps that room on every item of a run, whether it draws the tail or
/// not, so the bubbles of a run line up; where bubbles have no tails (``BubbleTokens/drawsTail``) it keeps none.
///
/// ```swift
/// @Environment(\.resolvedTheme) private var theme
///
/// let shape = BubbleShape(side: .trailing, run: .first, in: theme)
/// Text(message.text)
///     .padding(theme.spacing.medium)
///     .padding(.trailing, shape.tailWidth)
///     .surface(.outgoingBubble, in: shape)
/// ```
///
/// - States: the author's side, leading or trailing, which mirrors in right-to-left layouts with the rest of the
///   screen; the item's ``RunPosition``; and whether bubbles draw tails where it's drawn, as the theme's and the
///   app's ``BubbleTokens`` say.
/// - Corners: the theme's medium radius, and its small one where the bubble meets the next item of its run.
///
/// Don't draw a bubble's fill or edge yourself: give the shape to `surface(_:in:)` with ``SurfaceRole/outgoingBubble``
/// or ``SurfaceRole/incomingBubble``. A shape has nothing for VoiceOver: the bubble it outlines is the element. It
/// only draws, and writes nothing to the log.
///
/// - Made of: a path with the theme's medium and small corner radii, and a tail where bubbles have tails.
/// - Used by: ``ThemePicker``'s samples, ``TypingIndicator``'s bubble, and an app's message and typing bubbles, as the
///   shape it gives `surface(_:in:)`.
public struct BubbleShape: InsettableShape {
    /// The side the author's tail points at: trailing for the person using the app, leading for everyone else.
    public var side: HorizontalEdge
    /// Where the item sits in its run, which decides the tail and the tighter corners.
    public var run: RunPosition
    /// The radius of the corners that meet nothing: the theme's medium radius.
    let radius: CGFloat
    /// The radius of the corners on the author's side where the bubble meets another item of its run: the theme's
    /// small radius.
    let joinedRadius: CGFloat
    /// The room kept for the tail on the author's side, on every item: pad the content by it there. Zero where
    /// bubbles have no tails.
    public let tailWidth: CGFloat

    private var inset: CGFloat = 0

    /// A bubble on `side`, at `run`'s position in its run, in `theme` where it's drawn: its corners, and whether
    /// bubbles have tails there.
    ///
    /// - Parameters:
    ///   - side: The author's side: trailing for the person using the app, leading for everyone else.
    ///   - run: Where the item sits in its run of items from one author.
    ///   - theme: The theme where the bubble is drawn, `\.resolvedTheme`: its medium and small radii, and its
    ///     bubble tokens, with the app's overrides there.
    public init(side: HorizontalEdge, run: RunPosition, in theme: ResolvedTheme) {
        self.init(
            side: side,
            run: run,
            corners: theme.corners,
            drawsTail: theme.components.bubble.drawsTail ?? true
        )
    }

    /// A bubble on `side`, at `run`'s position in its run, with `corners`' radii, and a tail if `drawsTail`.
    init(side: HorizontalEdge, run: RunPosition, corners: Theme.Corners, drawsTail: Bool) {
        self.side = side
        self.run = run
        radius = corners.medium
        joinedRadius = min(corners.small, corners.medium)
        tailWidth = drawsTail ? BubbleMetrics.tailWidth : 0
    }

    /// Whether this item draws the tail: the first item of its run, alone or not, where bubbles have tails.
    public var drawsTail: Bool {
        tailWidth > 0 && !run.continuesPrevious
    }

    /// Mirrors in right-to-left layouts, so the author's side stays the side the layout calls trailing or leading.
    public nonisolated var layoutDirectionBehavior: LayoutDirectionBehavior {
        .mirrors
    }

    /// The bubble's outline in `rect`, drawn for a left-to-right layout; SwiftUI mirrors it in a right-to-left one.
    public nonisolated func path(in rect: CGRect) -> Path {
        let rect = rect.insetBy(dx: inset, dy: inset)
        guard rect.width > 0, rect.height > 0 else { return Path() }
        let path = pathWithAuthorOnTheRight(in: rect)
        guard side == .leading else { return path }
        return path.applying(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: rect.minX + rect.maxX, ty: 0))
    }

    /// The shape inset by `amount` on every side, as a border drawn inside it asks.
    public nonisolated func inset(by amount: CGFloat) -> BubbleShape {
        var shape = self
        shape.inset += amount
        return shape
    }

    /// The outline of a bubble whose author's side is on the right: its tail, when it has one, comes to a point at
    /// the top right corner of `rect`.
    private nonisolated func pathWithAuthorOnTheRight(in rect: CGRect) -> Path {
        let body = CGRect(x: rect.minX, y: rect.minY, width: max(rect.width - tailWidth, 0), height: rect.height)
        let largest = min(body.width, body.height) / 2
        let outer = max(min(radius - inset, largest), 0)
        let joined = max(min(joinedRadius - inset, largest), 0)
        let topRight = run.continuesPrevious ? joined : outer
        let bottomRight = run.continuesNext ? joined : outer

        var path = Path()
        path.move(to: CGPoint(x: body.minX + outer, y: body.minY))
        if drawsTail {
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addQuadCurve(
                to: CGPoint(x: body.maxX, y: body.minY + min(BubbleMetrics.tailDepth, body.height - bottomRight)),
                control: CGPoint(x: body.maxX + BubbleMetrics.tailCurve, y: body.minY + BubbleMetrics.tailCurve)
            )
        } else {
            path.addArc(
                tangent1End: CGPoint(x: body.maxX, y: body.minY),
                tangent2End: CGPoint(x: body.maxX, y: body.maxY),
                radius: topRight
            )
        }
        path.addArc(
            tangent1End: CGPoint(x: body.maxX, y: body.maxY),
            tangent2End: CGPoint(x: body.minX, y: body.maxY),
            radius: bottomRight
        )
        path.addArc(
            tangent1End: CGPoint(x: body.minX, y: body.maxY),
            tangent2End: CGPoint(x: body.minX, y: body.minY),
            radius: outer
        )
        path.addArc(
            tangent1End: CGPoint(x: body.minX, y: body.minY),
            tangent2End: CGPoint(x: body.maxX, y: body.minY),
            radius: outer
        )
        path.closeSubpath()
        return path
    }
}

/// The size of a bubble's tail: the same in every theme, since the tail's size isn't a choice a theme makes; whether
/// there's a tail at all is (``BubbleTokens/drawsTail``).
enum BubbleMetrics {
    /// How far the tail reaches past the bubble's body, and so the room every bubble keeps for it, in points.
    static let tailWidth: CGFloat = 7
    /// How far down the author's side the tail runs before it meets the body, in points; less on a short bubble.
    static let tailDepth: CGFloat = 10
    /// How far the curve of the tail bows out past the body, down and across, in points.
    static let tailCurve: CGFloat = 2
}

#Preview("Bubble shape") {
    ThemesPreview {
        BubbleShapePreview()
    }
}

/// A run of three outgoing bubbles, an incoming one, and one in corners without tails, on the theme's bubble surfaces.
private struct BubbleShapePreview: View {
    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(spacing: theme.spacing.xxSmall) {
            ForEach([RunPosition.first, .middle, .last], id: \.self) { run in
                bubble(side: .trailing, run: run, role: .outgoingBubble)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            bubble(side: .leading, run: .alone, role: .incomingBubble)
                .frame(maxWidth: .infinity, alignment: .leading)
            bubble(side: .leading, run: .alone, role: .incomingBubble, tails: false)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func bubble(side: HorizontalEdge, run: RunPosition, role: SurfaceRole, tails: Bool = true) -> some View {
        let shape = BubbleShape(side: side, run: run, corners: theme.corners, drawsTail: tails)
        return Text(verbatim: "\(run)")
            .padding(theme.spacing.small)
            .padding(side == .leading ? .leading : .trailing, shape.tailWidth)
            .surface(role, in: shape)
    }
}
