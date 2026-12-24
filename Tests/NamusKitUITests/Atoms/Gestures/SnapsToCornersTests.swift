import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

struct SnapsToCornersTests {
    private static let area = CGSize(width: 400, height: 800)
    private static let tile = CGSize(width: 100, height: 150)
    private static let inset: CGFloat = 16

    /// A phone's bars: the status bar above, the Home indicator below, and a landscape phone's sensor housing on the
    /// left, with a narrower margin on the right, so each side differs. Leading is the left: they're given outside the
    /// layout direction, as a phone places its bars.
    private static let bars = EdgeInsets(top: 50, leading: 40, bottom: 30, trailing: 20)

    private static func layout(_ layoutDirection: LayoutDirection) -> CornerSnap.Layout {
        CornerSnap.Layout(size: tile, area: area, inset: inset, layoutDirection: layoutDirection)
    }

    private static func nearest(
        to point: CGPoint,
        allowed: ScreenCorner.Set = .all,
        layoutDirection: LayoutDirection = .leftToRight
    ) -> ScreenCorner? {
        layout(layoutDirection).nearest(to: point, allowed: allowed)
    }

    @Test("Let go, it settles in the corner nearest where the drag was heading")
    func nearestCorner() {
        #expect(Self.nearest(to: CGPoint(x: 60, y: 90)) == .topLeading)
        #expect(Self.nearest(to: CGPoint(x: 350, y: 120)) == .topTrailing)
        #expect(Self.nearest(to: CGPoint(x: 40, y: 700)) == .bottomLeading)
        #expect(Self.nearest(to: CGPoint(x: 390, y: 760)) == .bottomTrailing)
    }

    @Test("Only allowed corners: a view that must stay at the top goes to the nearer top corner")
    func allowedCorners() {
        #expect(Self.nearest(to: CGPoint(x: 40, y: 760), allowed: .top) == .topLeading)
        #expect(Self.nearest(to: CGPoint(x: 390, y: 760), allowed: .top) == .topTrailing)
        #expect(Self.nearest(to: CGPoint(x: 40, y: 40), allowed: []) == nil)
    }

    /// Where the drag heads is counted from the corner the view rests in, never from a frame measured during the drag,
    /// which has moved with the finger already: counted twice, a short drag from one corner headed for the other.
    @MainActor
    @Test(
        "A short drag toward the middle stays in its corner; a long one settles in the other",
        arguments: LayoutDirection.allCases
    )
    func headingFromItsCorner(direction: LayoutDirection) {
        // From the bottom right, or the bottom left where the right is leading: centre x 334, or 66. Toward the middle,
        // 80 points ends at x 254, or 146, nearer its own corner; 200 points ends at x 134, or 266, nearer the other.
        let towardMiddle: CGFloat = direction == .leftToRight ? -1 : 1
        let layout = Self.layout(direction)
        for (distance, expected) in [(80.0, ScreenCorner.bottomTrailing), (200.0, .bottomLeading)] {
            let corner = HeldValue(ScreenCorner.bottomTrailing)
            let drag = CGSize(width: towardMiddle * distance, height: 0)
            CornerSnap.Rest.corner(corner.binding, allowed: .all).settle(in: layout, translation: drag, heading: drag)
            #expect(corner.value == expected, "\(direction), \(distance) points toward the middle")
        }
    }

    /// Frames and drags are measured as the screen shows them in every layout direction (measured with a hosting
    /// view), so the left of the screen is the trailing side in right-to-left languages.
    @Test("In right-to-left languages the left of the screen is the trailing side")
    func rightToLeft() {
        #expect(Self.nearest(to: CGPoint(x: 60, y: 90), layoutDirection: .rightToLeft) == .topTrailing)
        #expect(Self.nearest(to: CGPoint(x: 390, y: 760), layoutDirection: .rightToLeft) == .bottomLeading)
        #expect(Self.layout(.rightToLeft).restingCentre(.topLeading) == CGPoint(x: 400 - 16 - 50, y: 16 + 75))
        #expect(Self.layout(.leftToRight).restingCentre(.bottomTrailing) == CGPoint(x: 400 - 16 - 50, y: 800 - 16 - 75))
        let drag = CornerSnap.offset(translation: CGSize(width: 30, height: 12), layoutDirection: .rightToLeft)
        #expect(drag == CGSize(width: -30, height: 12), "offset(_:) runs toward the trailing edge")
        #expect(CornerSnap.offset(translation: CGSize(width: 30, height: 12), layoutDirection: .leftToRight)
            == CGSize(width: 30, height: 12))
    }

    /// Video ignores the safe area under a tile in a space that keeps to it, as the doc says to lay out a call. SwiftUI
    /// reports the full safe area to a view already inside it, and nothing at all to a view inside a space that
    /// ignores it, so a tile that added the insets it read rested twice as far in here, and under the bars there.
    @MainActor
    @Test(
        "Over full-screen video it rests the theme's spacing in from the bars, in each corner and layout direction",
        arguments: LayoutDirection.allCases, ScreenCorner.allCases
    )
    func restsClearOfTheBars(direction: LayoutDirection, corner: ScreenCorner) throws {
        let screen = "screen"
        let resting = RestingFrame()
        let call = ZStack {
            Color.black
                .ignoresSafeArea()
            Color.red
                .frame(width: Self.tile.width, height: Self.tile.height)
                .onGeometryChange(for: CGRect.self) { proxy in
                    proxy.frame(in: .named(screen))
                } action: { frame in
                    resting.frame = frame
                }
                .snapsToCorners(corner: .constant(corner))
        }
        .environment(\.layoutDirection, direction)
        .safeAreaPadding(Self.bars)
        .frame(width: Self.area.width, height: Self.area.height)
        .coordinateSpace(.named(screen))
        _ = ImageRenderer(content: call).cgImage

        let frame = try #require(resting.frame)
        let spacing = EnvironmentValues().resolvedTheme.spacing.medium
        let isOnLeft = corner.isLeading == (direction == .leftToRight)
        let left = Self.bars.leading + spacing
        let right = Self.area.width - Self.bars.trailing - spacing - Self.tile.width
        let top = Self.bars.top + spacing
        let bottom = Self.area.height - Self.bars.bottom - spacing - Self.tile.height
        let expected = CGPoint(x: isOnLeft ? left : right, y: corner.isTop ? top : bottom)
        #expect(frame.origin == expected, "\(direction), \(corner): rests at \(frame.origin)")
        #expect(frame.size == Self.tile)
    }

    @Test("A corner that isn't allowed rests in the first allowed one")
    func resting() {
        #expect(CornerSnap.resting(.bottomTrailing, allowed: .all) == .bottomTrailing)
        #expect(CornerSnap.resting(.bottomTrailing, allowed: .top) == .topLeading)
        #expect(CornerSnap.resting(.bottomLeading, allowed: .trailing) == .topTrailing)
        #expect(CornerSnap.resting(.topLeading, allowed: []) == .topLeading)
    }

    @Test("Assistive technologies offer a move to every other allowed corner, named as the screen shows it")
    func accessibility() {
        let accessibility = CornerSnap.accessibility(
            resting: .bottomTrailing,
            allowed: .all,
            layoutDirection: .leftToRight
        )
        #expect(accessibility.actions.map { $0.action.value(as: ScreenCorner.self) }
            == [.topLeading, .topTrailing, .bottomLeading])
        #expect(accessibility.actions.map(\.name.english)
            == ["Move to Top Left", "Move to Top Right", "Move to Bottom Left"])
        #expect(accessibility.label == .own, "the view keeps its own label")
        #expect(accessibility.activation == nil)
        #expect((accessibility.minimumHitSide ?? 0) >= HitArea.minimumSize)
        let topOnly = CornerSnap.accessibility(resting: .topLeading, allowed: .top, layoutDirection: .leftToRight)
        #expect(topOnly.actions.map { $0.action.value(as: ScreenCorner.self) } == [.topTrailing])
    }

    @Test("A move's name says where it goes on the screen: the leading corner is the right in right-to-left languages")
    func actionNames() {
        for corner in ScreenCorner.allCases {
            let mirrored = ScreenCorner(isTop: corner.isTop, isLeading: !corner.isLeading)
            #expect(CornerSnap.actionName(corner, layoutDirection: .rightToLeft)
                == CornerSnap.actionName(mirrored, layoutDirection: .leftToRight))
        }
        #expect(CornerSnap.actionName(.topLeading, layoutDirection: .leftToRight)
            != CornerSnap.actionName(.topTrailing, layoutDirection: .leftToRight))
        for word in ["Move to Top Left", "Move to Top Right", "Move to Bottom Left", "Move to Bottom Right"] {
            #expect(StringCatalogTests.kitWords.contains(word))
        }
    }
}

/// Where a tile was laid out, as SwiftUI last reported it.
@MainActor
private final class RestingFrame {
    var frame: CGRect?
}
