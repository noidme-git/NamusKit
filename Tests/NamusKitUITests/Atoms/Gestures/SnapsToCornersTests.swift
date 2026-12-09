import SwiftUI
import Testing
@testable import NamusKitUI

struct SnapsToCornersTests {
    private static let area = CGSize(width: 400, height: 800)
    private static let tile = CGSize(width: 100, height: 150)
    private static let inset: CGFloat = 16

    private static func layout(
        _ layoutDirection: LayoutDirection,
        safeArea: EdgeInsets = EdgeInsets()
    ) -> CornerSnap.Layout {
        CornerSnap.Layout(
            size: tile,
            area: area,
            insets: CornerSnap.insets(spacing: inset, safeArea: safeArea),
            layoutDirection: layoutDirection
        )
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

    @Test("It rests the spacing in from the safe area: nothing more where the area keeps to it")
    func insets() {
        #expect(CornerSnap.insets(spacing: Self.inset, safeArea: EdgeInsets())
            == EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16))
        let phone = EdgeInsets(top: 59, leading: 0, bottom: 34, trailing: 0)
        #expect(CornerSnap.insets(spacing: Self.inset, safeArea: phone)
            == EdgeInsets(top: 59 + 16, leading: 16, bottom: 34 + 16, trailing: 16))
    }

    /// Full-screen video ignores the safe area, and the tile rested under the status bar and the Home indicator.
    @Test("In an area that reaches under the bars, it rests clear of them, on each side as the screen shows it")
    func clearOfBars() {
        let phone = EdgeInsets(top: 59, leading: 0, bottom: 34, trailing: 0)
        let layout = Self.layout(.leftToRight, safeArea: phone)
        #expect(layout.restingCentre(.topLeading) == CGPoint(x: 16 + 50, y: 59 + 16 + 75))
        #expect(layout.restingCentre(.bottomTrailing) == CGPoint(x: 400 - 16 - 50, y: 800 - 34 - 16 - 75))
        // Landscape: the sensor housing on the leading side, the Home indicator below.
        let landscape = EdgeInsets(top: 0, leading: 59, bottom: 21, trailing: 0)
        // Whole points, as above: a CGFloat member against bare literal arithmetic inside #expect miscompares on
        // this toolchain even when the values match.
        let leftToRight = Self.layout(.leftToRight, safeArea: landscape)
        #expect(leftToRight.restingCentre(.topLeading) == CGPoint(x: 59 + 16 + 50, y: 16 + 75))
        #expect(leftToRight.restingCentre(.topTrailing) == CGPoint(x: 400 - 16 - 50, y: 16 + 75))
        // Leading is the right of the screen in right-to-left languages.
        let rightToLeft = Self.layout(.rightToLeft, safeArea: landscape)
        #expect(rightToLeft.restingCentre(.topLeading) == CGPoint(x: 400 - 59 - 16 - 50, y: 16 + 75))
        #expect(rightToLeft.restingCentre(.topTrailing) == CGPoint(x: 16 + 50, y: 16 + 75))
        #expect(rightToLeft.restingCentre(.bottomLeading) == CGPoint(x: 400 - 59 - 16 - 50, y: 800 - 21 - 16 - 75))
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
        let element = CornerSnap.element(resting: .bottomTrailing, allowed: .all, layoutDirection: .leftToRight)
        #expect(element.actions.map(\.action) == [.topLeading, .topTrailing, .bottomLeading])
        #expect(element.actions.map(\.name) == [
            CornerSnap.actionName(.topLeading, layoutDirection: .leftToRight),
            CornerSnap.actionName(.topTrailing, layoutDirection: .leftToRight),
            CornerSnap.actionName(.bottomLeading, layoutDirection: .leftToRight)
        ])
        #expect(element.label == nil, "the view keeps its own label")
        #expect(element.hitSide >= HitArea.minimumSize)
        let topOnly = CornerSnap.element(resting: .topLeading, allowed: .top, layoutDirection: .leftToRight)
        #expect(topOnly.actions.map(\.action) == [.topTrailing])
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
        for word in ["Move to top left", "Move to top right", "Move to bottom left", "Move to bottom right"] {
            #expect(StringCatalogTests.kitWords.contains(word))
        }
    }
}
