import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// `snapsToCorners(free:)`: a floating view rests wherever it's dropped, kept inside the room it may move in, clear of
/// the bars, at the same share of the room when the area turns; and the named moves still take it to each corner.
struct SnapsToCornersFreeTests {
    private static let area = CGSize(width: 400, height: 800)
    private static let tile = CGSize(width: 100, height: 150)
    private static let inset: CGFloat = 16

    /// A phone's bars, each side different, given outside the layout direction, as a phone places them: leading is
    /// the left.
    private static let bars = EdgeInsets(top: 50, leading: 40, bottom: 30, trailing: 20)

    /// The room the tile may move in, in the area below: 268 points across and 618 down.
    private static func layout(_ direction: LayoutDirection) -> CornerSnap.Layout {
        CornerSnap.Layout(size: tile, area: area, inset: inset, layoutDirection: direction)
    }

    @Test("Let go, it rests where it was dropped: its share of the room from the leading and the top edges")
    func restsWhereDropped() {
        // Its centre a quarter of the way across the room, from the left, and half way down.
        let centre = CGPoint(x: 16 + 50 + 67, y: 16 + 75 + 309)
        #expect(Self.layout(.leftToRight).spot(droppedAt: centre) == UnitPoint(x: 0.25, y: 0.5))
        #expect(
            Self.layout(.rightToLeft).spot(droppedAt: centre) == UnitPoint(x: 0.75, y: 0.5),
            "measured from the right, the leading edge, in right-to-left languages"
        )
    }

    @Test("A drop past an edge rests at that edge: it never leaves the room", arguments: LayoutDirection.allCases)
    func keptInside(direction: LayoutDirection) {
        let layout = Self.layout(direction)
        let isLeftToRight = direction == .leftToRight
        #expect(layout.spot(droppedAt: CGPoint(x: -300, y: -40)) == (isLeftToRight ? .topLeading : .topTrailing))
        #expect(layout.spot(droppedAt: CGPoint(x: 900, y: 2_000)) == (isLeftToRight ? .bottomTrailing : .bottomLeading))
    }

    @Test(
        "Where it rests and where it's dropped agree, so letting go moves it nowhere",
        arguments: LayoutDirection.allCases
    )
    func dropsWhereItRests(direction: LayoutDirection) {
        let layout = Self.layout(direction)
        for spot in [UnitPoint(x: 0.25, y: 0.5), UnitPoint(x: 0.75, y: 0.125), .topLeading, .bottomTrailing, .center] {
            #expect(layout.spot(droppedAt: layout.restingCentre(at: spot)) == spot, "\(direction), \(spot)")
        }
    }

    /// The drop starts where the view rests, never where it was last measured: measured during the drag, its frame has
    /// moved with the finger already, so adding the drag to it again left the view the drag's length past the finger.
    @MainActor
    @Test(
        "Let go, it rests under the finger: as far from where it rested as the drag went, however fast",
        arguments: [(LayoutDirection.leftToRight, 193.0), (.rightToLeft, 327.0)]
    )
    func dropFollowsTheFinger(direction: LayoutDirection, centreX: CGFloat) {
        // Its centre a quarter of the room from the leading edge: x 133 from the left, or 267 from the left where the
        // right is leading; dragged 60 points to the right, and flung on.
        let position = HeldValue(UnitPoint(x: 0.25, y: 0.5))
        let layout = Self.layout(direction)
        CornerSnap.Rest.free(position.binding)
            .settle(in: layout, translation: CGSize(width: 60, height: 0), heading: CGSize(width: 300, height: 40))
        let rested = layout.restingCentre(at: position.value)
        #expect(abs(rested.x - centreX) < 0.001, "\(direction): its centre rests at x \(rested.x)")
        #expect(abs(rested.y - 400) < 0.001, "\(direction): its centre rests at y \(rested.y)")
    }

    @Test("A corner's spot is the room's corner, named as SwiftUI's unit points are, and its centre the snap's")
    func cornerSpots() {
        #expect(ScreenCorner.allCases.map(\.spot) == [.topLeading, .topTrailing, .bottomLeading, .bottomTrailing])
        #expect(CornerSnap.corner(at: .bottomTrailing) == .bottomTrailing)
        #expect(CornerSnap.corner(at: UnitPoint(x: 0.25, y: 1)) == nil, "between two corners")
        for direction in LayoutDirection.allCases {
            let layout = Self.layout(direction)
            for corner in ScreenCorner.allCases {
                #expect(layout.restingCentre(at: corner.spot) == layout.restingCentre(corner))
            }
        }
    }

    @Test("A spot the app gives outside the room rests at the nearest edge")
    func appsSpotKeptInside() {
        #expect(CornerSnap.keptInside(UnitPoint(x: 1.5, y: -0.25)) == .topTrailing)
        #expect(CornerSnap.keptInside(UnitPoint(x: 0.25, y: 0.5)) == UnitPoint(x: 0.25, y: 0.5))
    }

    @Test("The named moves take it to each corner: all four from between them, the other three from one of them")
    func moves() {
        let between = CornerSnap.accessibility(resting: nil, allowed: .all, layoutDirection: .leftToRight)
        #expect(between.actions.map { $0.action.value(as: ScreenCorner.self) } == ScreenCorner.allCases)
        #expect(between.actions.map(\.name.english)
            == ["Move to top left", "Move to top right", "Move to bottom left", "Move to bottom right"])
        #expect(between.label == .own, "the view keeps its own label")
        let inCorner = CornerSnap.accessibility(
            resting: CornerSnap.corner(at: .topTrailing),
            allowed: .all,
            layoutDirection: .rightToLeft
        )
        #expect(inCorner.actions.map { $0.action.value(as: ScreenCorner.self) }
            == [.topLeading, .bottomLeading, .bottomTrailing])
        #expect(inCorner.actions.map(\.name.english)
            == ["Move to top right", "Move to bottom right", "Move to bottom left"])
    }

    @MainActor
    @Test("Drawn, it rests at its spot, the theme's spacing clear of the bars, in both directions", arguments: [
        LayoutDirection.leftToRight, .rightToLeft
    ])
    func restsAtItsSpot(direction: LayoutDirection) throws {
        let spot = UnitPoint(x: 0.25, y: 0.5)
        let frame = try Self.drawnFrame(spot: spot, direction: direction, area: Self.area)
        let expected = Self.expectedOrigin(spot: spot, direction: direction, area: Self.area)
        #expect(abs(frame.minX - expected.x) <= 0.5, "\(direction): rests at \(frame.origin), not \(expected)")
        #expect(abs(frame.minY - expected.y) <= 0.5, "\(direction): rests at \(frame.origin), not \(expected)")
        #expect(frame.size == Self.tile)
    }

    @MainActor
    @Test("Turned on its side, it rests at the same share of the new room, inside it and clear of the bars")
    func turned() throws {
        let spot = UnitPoint(x: 0.75, y: 1)
        let turned = CGSize(width: Self.area.height, height: Self.area.width)
        let frame = try Self.drawnFrame(spot: spot, direction: .leftToRight, area: turned)
        let expected = Self.expectedOrigin(spot: spot, direction: .leftToRight, area: turned)
        #expect(abs(frame.minX - expected.x) <= 0.5 && abs(frame.minY - expected.y) <= 0.5, "rests at \(frame.origin)")
        let spacing = EnvironmentValues().resolvedTheme.spacing.medium
        #expect(frame.maxY <= turned.height - Self.bars.bottom - spacing + 0.5, "above the bottom bar")
        #expect(frame.maxX <= turned.width - Self.bars.trailing - spacing + 0.5, "clear of the right edge")
    }

    @MainActor
    @Test("Drawn with a spot outside the room, it rests at the nearest corner, clear of the bars")
    func drawnKeptInside() throws {
        let frame = try Self.drawnFrame(spot: UnitPoint(x: 1.5, y: -0.25), direction: .leftToRight, area: Self.area)
        let expected = Self.expectedOrigin(spot: .topTrailing, direction: .leftToRight, area: Self.area)
        #expect(frame.origin == expected, "rests at \(frame.origin)")
    }

    /// Where a tile resting at `spot` starts, as the screen shows it: its share of the room inside the bars and the
    /// theme's spacing, from the leading edge and the top.
    private static func expectedOrigin(spot: UnitPoint, direction: LayoutDirection, area: CGSize) -> CGPoint {
        let spacing = EnvironmentValues().resolvedTheme.spacing.medium
        let across = area.width - bars.leading - bars.trailing - 2 * spacing - tile.width
        let down = area.height - bars.top - bars.bottom - 2 * spacing - tile.height
        let fromLeading = spot.x * across
        return CGPoint(
            x: direction == .leftToRight
                ? bars.leading + spacing + fromLeading
                : area.width - bars.trailing - spacing - fromLeading - tile.width,
            y: bars.top + spacing + spot.y * down
        )
    }

    /// Where a tile placed freely at `spot` is laid out, over full-screen video in an area of `area` with bars, as a
    /// call lays out your own camera.
    @MainActor
    private static func drawnFrame(spot: UnitPoint, direction: LayoutDirection, area: CGSize) throws -> CGRect {
        let screen = "screen"
        let laidOut = LaidOutFrame()
        let call = ZStack {
            Color.black
                .ignoresSafeArea()
            Color.red
                .frame(width: tile.width, height: tile.height)
                .onGeometryChange(for: CGRect.self) { proxy in
                    proxy.frame(in: .named(screen))
                } action: { frame in
                    laidOut.frame = frame
                }
                .snapsToCorners(free: .constant(spot))
        }
        .environment(\.layoutDirection, direction)
        .safeAreaPadding(bars)
        .frame(width: area.width, height: area.height)
        .coordinateSpace(.named(screen))
        _ = ImageRenderer(content: call).cgImage
        return try #require(laidOut.frame)
    }
}

/// Where a tile was laid out, as SwiftUI last reported it.
@MainActor
private final class LaidOutFrame {
    var frame: CGRect?
}
