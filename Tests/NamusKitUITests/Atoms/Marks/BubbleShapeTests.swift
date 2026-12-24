import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A bubble's outline: the tail on a run's first item, the tighter corners where it meets its run, the room kept for
/// the tail, and the mirroring in right-to-left layouts.
@MainActor
struct BubbleShapeTests {
    /// A bubble 200 by 60 points, the theme's rounded corners: radii of 12 and 8, and a 7-point tail.
    static let rect = CGRect(x: 0, y: 0, width: 200, height: 60)
    /// Just inside the tail's point at the top right: inside the curve, past the body's edge at 193.
    static let tailPoint = CGPoint(x: 197, y: 1)
    /// Near the body's bottom right corner: inside an 8-point corner, outside a 12-point one.
    static let bottomCorner = CGPoint(x: 190, y: 57)
    /// Near the body's top right corner: inside an 8-point corner, outside a 12-point one.
    static let topCorner = CGPoint(x: 190, y: 3)

    static func path(_ side: HorizontalEdge, _ run: RunPosition, drawsTail: Bool = true) -> Path {
        BubbleShape(side: side, run: run, corners: .rounded, drawsTail: drawsTail).path(in: rect)
    }

    @Test("The first item of a run, alone or not, points at its author with a tail; the rest keep the room for it",
          arguments: RunPosition.allCases)
    func tail(run: RunPosition) {
        let shape = BubbleShape(side: .trailing, run: run, corners: .rounded, drawsTail: true)
        let drawsTail = run == .first || run == .alone
        #expect(shape.drawsTail == drawsTail)
        #expect(shape.tailWidth == BubbleMetrics.tailWidth)
        #expect(Self.path(.trailing, run).contains(Self.tailPoint) == drawsTail)
        // Below the tail, the strip kept for it is empty on every item.
        #expect(!Self.path(.trailing, run).contains(CGPoint(x: 196, y: 40)))
    }

    @Test("Corners tighten on the author's side where the bubble meets the items before and after it")
    func joinedCorners() {
        #expect(Self.path(.trailing, .first).contains(Self.bottomCorner))
        #expect(!Self.path(.trailing, .alone).contains(Self.bottomCorner))
        #expect(Self.path(.trailing, .middle).contains(Self.topCorner))
        #expect(Self.path(.trailing, .middle).contains(Self.bottomCorner))
        #expect(Self.path(.trailing, .last).contains(Self.topCorner))
        #expect(!Self.path(.trailing, .last).contains(Self.bottomCorner))
        // The side away from the author keeps the full radius.
        #expect(!Self.path(.trailing, .middle).contains(CGPoint(x: 3, y: 3)))
    }

    @Test("A leading bubble is the trailing one mirrored: its tail and its room on the left")
    func leading() {
        let path = Self.path(.leading, .first)
        #expect(path.contains(CGPoint(x: Self.rect.width - Self.tailPoint.x, y: Self.tailPoint.y)))
        #expect(!path.contains(Self.tailPoint))
        #expect(!Self.path(.leading, .middle).contains(CGPoint(x: 4, y: 40)))
    }

    @Test("Without tails, bubbles keep no room for one and take the whole width")
    func tailless() {
        let shape = BubbleShape(side: .trailing, run: .first, corners: .rounded, drawsTail: false)
        #expect(shape.tailWidth == 0 && !shape.drawsTail)
        #expect(Self.path(.trailing, .middle, drawsTail: false).contains(CGPoint(x: 196, y: 40)))
        #expect(!Self.path(.trailing, .first, drawsTail: false).contains(Self.tailPoint))
    }

    @Test("Bubbles have tails unless the theme's or the subtree's bubble tokens turn them off, the nearest last")
    func tailsFromTokens() {
        let standard = ResolvedTheme(theme: .glass, settings: .standard)
        #expect(BubbleShape(side: .trailing, run: .first, in: standard).drawsTail)
        let tailless = Theme(components: Theme.Components(bubble: BubbleTokens(drawsTail: false)))
        let themed = ResolvedTheme(theme: tailless, settings: .standard)
        #expect(!BubbleShape(side: .trailing, run: .first, in: themed).drawsTail)
        let restored = ResolvedTheme(
            theme: tailless,
            settings: .standard,
            overrides: Theme.Components(bubble: BubbleTokens(drawsTail: true))
        )
        #expect(BubbleShape(side: .trailing, run: .first, in: restored).drawsTail)
        #expect(BubbleShape(side: .leading, run: .middle, in: standard).radius == Theme.Corners.rounded.medium)
    }

    @Test("The radii are the theme's: medium, and small where the bubble meets its run, never more than medium")
    func radii() {
        for corners in [Theme.Corners.sharp, .rounded, .round] {
            let shape = BubbleShape(side: .leading, run: .middle, corners: corners, drawsTail: true)
            #expect(shape.radius == corners.medium)
            #expect(shape.joinedRadius == min(corners.small, corners.medium))
        }
    }

    @Test("A short or narrow bubble keeps its corners inside it, and an inset shape sits inside the shape")
    func smallAndInset() {
        let short = CGRect(x: 0, y: 0, width: 40, height: 10)
        let path = BubbleShape(side: .trailing, run: .alone, corners: .round, drawsTail: true).path(in: short)
        #expect(short.contains(path.boundingRect.insetBy(dx: 0.01, dy: 0.01)))
        let inset = BubbleShape(side: .trailing, run: .first, corners: .rounded, drawsTail: true)
            .inset(by: 2)
            .path(in: Self.rect)
        #expect(Self.rect.insetBy(dx: 1.99, dy: 1.99).contains(inset.boundingRect))
        #expect(BubbleShape(side: .trailing, run: .first, corners: .rounded, drawsTail: true).path(in: .zero).isEmpty)
    }

    /// Drawn on screen, the shape follows the layout's direction: a trailing tail points right in a left-to-right
    /// layout and left in a right-to-left one.
    @Test("A trailing bubble's tail points at the trailing edge in either direction",
          arguments: [LayoutDirection.leftToRight, .rightToLeft])
    func mirrorsOnScreen(direction: LayoutDirection) throws {
        let view = BubbleShape(side: .trailing, run: .first, corners: .rounded, drawsTail: true)
            .fill(Color.red)
            .frame(width: 100, height: 40)
            .environment(\.layoutDirection, direction)
        let image = try #require(OffscreenDrawing.image(of: view))
        let scale = image.width / 100
        let pixels = try #require(Pixels(image))
        let right = pixels.colour(column: 97 * scale, row: 1 * scale).alpha > 0
        let left = pixels.colour(column: 2 * scale, row: 1 * scale).alpha > 0
        #expect(right == (direction == .leftToRight))
        #expect(left == (direction == .rightToLeft))
    }
}
