import CoreGraphics
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The swipe and the corner snap turn drags and frames, which SwiftUI measures as the screen shows them, into offsets,
/// which SwiftUI runs toward the trailing edge. These tests draw both each way off screen, so a SwiftUI that measured
/// or moved the other way fails here, rather than sending the swipe and the snap the wrong way in right-to-left
/// languages while the unit tests, which pin only the conversion, still pass.
///
/// What a hosting view can't show is the sign of a real finger's translation in a right-to-left language; that still
/// wants a check on a device.
@MainActor
struct GestureDirectionRenderingTests {
    /// The width of the strip a square is drawn in, in points.
    private static let strip: CGFloat = 200
    /// The side of the square, in points.
    private static let square: CGFloat = 20
    /// How far a finger moves, in points.
    private static let reach: CGFloat = 40

    /// The pixels of `view`, drawn in a strip in `direction`, and how many there are to a point.
    private static func drawn(_ view: some View, direction: LayoutDirection) throws -> (pixels: Pixels, scale: Int) {
        let inStrip = view
            .frame(width: Self.strip, height: Self.square)
            .environment(\.layoutDirection, direction)
        let image = try #require(OffscreenDrawing.image(of: inStrip))
        try #require(image.width % Int(Self.strip) == 0, "drawn at a fractional scale: \(image.width) pixels")
        return (try #require(Pixels(image)), image.width / Int(Self.strip))
    }

    /// The middle of what `view` draws, in points from the left of the strip, drawn in `direction`.
    private static func middle(of view: some View, direction: LayoutDirection) throws -> CGFloat {
        let (pixels, scale) = try drawn(view, direction: direction)
        let columns = (0..<pixels.width).filter { column in
            (0..<pixels.height).contains { row in pixels.colour(column: column, row: row).alpha > 0 }
        }
        let first = try #require(columns.first)
        let last = try #require(columns.last)
        return CGFloat(first + last + 1) / 2 / CGFloat(scale)
    }

    /// A square in the middle of the strip, moved `offset` points as `offset(x:)` takes it.
    private static func movedSquare(offset: CGFloat) -> some View {
        Color.red
            .frame(width: square, height: square)
            .offset(x: offset)
    }

    @Test(
        "A swipe moves the item the way the finger went, from either edge, in both directions",
        arguments: [HorizontalEdge.leading, .trailing], LayoutDirection.allCases
    )
    func swipeFollowsTheFinger(edge: HorizontalEdge, direction: LayoutDirection) throws {
        // Away from `edge`, as the screen reports a finger: toward the trailing side for a leading swipe, which is
        // rightward in left-to-right languages and leftward in right-to-left ones.
        let towardTrailing = direction == .rightToLeft ? -Self.reach : Self.reach
        let finger = edge == .leading ? towardTrailing : -towardTrailing
        let drag = EdgeSwipeDrag().changed(
            translation: CGSize(width: finger, height: 0),
            edge: edge,
            layoutDirection: direction,
            threshold: EdgeSwipeMetrics.threshold
        )
        let middle = try Self.middle(of: Self.movedSquare(offset: drag.offset(edge: edge)), direction: direction)
        #expect(abs(middle - (Self.strip / 2 + finger)) < 1, "\(edge), \(direction): drawn at \(middle)")
    }

    @Test("A floating view follows the finger as the screen shows it, in both directions", arguments: [
        LayoutDirection.leftToRight, .rightToLeft
    ])
    func cornerDragFollowsTheFinger(direction: LayoutDirection) throws {
        for finger in [Self.reach, -Self.reach] {
            let offset = CornerSnap.offset(translation: CGSize(width: finger, height: 0), layoutDirection: direction)
            let view = Color.red
                .frame(width: Self.square, height: Self.square)
                .offset(offset)
            let middle = try Self.middle(of: view, direction: direction)
            #expect(abs(middle - (Self.strip / 2 + finger)) < 1, "\(direction), \(finger): drawn at \(middle)")
        }
    }

    /// The corner snap finds the corner nearest a drag from frames in a named space, then names it leading or
    /// trailing; frames measured from the leading edge would send it to the opposite corner.
    @Test("A frame in a named space is measured as the screen shows it, in both directions", arguments: [
        LayoutDirection.leftToRight, .rightToLeft
    ])
    func framesAreAsTheScreenShowsThem(direction: LayoutDirection) throws {
        let space = "strip"
        // A square at the leading end: red where its frame says it's on the right of the strip, blue on the left.
        let probe = Color.clear
            .frame(width: Self.square, height: Self.square)
            .background {
                GeometryReader { proxy in
                    proxy.frame(in: .named(space)).midX > Self.strip / 2 ? Color.red : Color.blue
                }
            }
            .frame(width: Self.strip, height: Self.square, alignment: .leading)
            .coordinateSpace(.named(space))
        let (pixels, scale) = try Self.drawn(probe, direction: direction)
        let isOnRight = direction == .rightToLeft
        let column = Int(isOnRight ? Self.strip - Self.square / 2 : Self.square / 2) * scale
        let drawn = pixels.colour(column: column, row: Int(Self.square / 2) * scale)
        #expect(drawn.alpha == 255, "the square is drawn at the leading end")
        #expect((drawn.colour.red > drawn.colour.blue) == isOnRight, "\(direction): \(drawn.colour)")
    }
}
