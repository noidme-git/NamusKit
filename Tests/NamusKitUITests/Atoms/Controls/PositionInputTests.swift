import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// How a row of positions, such as a rating's stars or a page indicator's dots, turns a touch, a drag, an arrow key and
/// a step into a position, in both layout directions; and the adjustment VoiceOver's swipes run.
@MainActor
struct PositionInputTests {
    @Test(
        "A touch takes the position under it, counted from the leading edge: the left, or the right right to left",
        arguments: [LayoutDirection.leftToRight, .rightToLeft]
    )
    func touchPosition(direction: LayoutDirection) {
        func position(_ x: CGFloat) -> Int {
            PositionInput.position(atX: x, width: 100, count: 5, layoutDirection: direction)
        }
        let isLeftToRight = direction == .leftToRight
        #expect(position(5) == (isLeftToRight ? 0 : 4))
        #expect(position(50) == 2)
        #expect(position(95) == (isLeftToRight ? 4 : 0))
        // Past either end: the position at that end.
        #expect(position(-20) == (isLeftToRight ? 0 : 4))
        #expect(position(140) == (isLeftToRight ? 4 : 0))
    }

    @Test("A row with no width, no positions or a touch that isn't a number gives the first position")
    func degenerateRows() {
        #expect(PositionInput.position(atX: 10, width: 0, count: 5, layoutDirection: .leftToRight) == 0)
        #expect(PositionInput.position(atX: 10, width: 100, count: 0, layoutDirection: .leftToRight) == 0)
        #expect(PositionInput.position(atX: .nan, width: 100, count: 5, layoutDirection: .rightToLeft) == 0)
    }

    @Test("Up and the arrow towards the trailing edge step up; down and the one towards the leading edge step down")
    func arrowKeys() {
        #expect(PositionInput.direction(for: .upArrow, layoutDirection: .leftToRight) == .increment)
        #expect(PositionInput.direction(for: .downArrow, layoutDirection: .rightToLeft) == .decrement)
        #expect(PositionInput.direction(for: .rightArrow, layoutDirection: .leftToRight) == .increment)
        #expect(PositionInput.direction(for: .leftArrow, layoutDirection: .leftToRight) == .decrement)
        #expect(PositionInput.direction(for: .rightArrow, layoutDirection: .rightToLeft) == .decrement)
        #expect(PositionInput.direction(for: .leftArrow, layoutDirection: .rightToLeft) == .increment)
        #expect(PositionInput.direction(for: .space, layoutDirection: .leftToRight) == nil)
    }

    @Test("A step stays within its range")
    func stepping() {
        #expect(PositionInput.stepped(2, .increment, in: 0...5) == 3)
        #expect(PositionInput.stepped(5, .increment, in: 0...5) == 5)
        #expect(PositionInput.stepped(0, .decrement, in: 0...5) == 0)
        #expect(PositionInput.stepped(9, .decrement, in: 0...5) == 5)
    }

    /// The row of a page indicator showing pages 3 to 9 of 12, 140 points wide: 20 points a dot.
    static let windowed = PositionRow(width: 140, positions: 3...9, layoutDirection: .leftToRight)

    @Test("A touch on a row whose positions don't start at 0 takes the one under it; past either end, that end's")
    func rowPosition() {
        #expect(Self.windowed.position(atX: 10) == 3)
        #expect(Self.windowed.position(atX: 90) == 7)
        // The minimum tap area reaches past the drawn row: there, the position at that end.
        #expect(Self.windowed.position(atX: -12) == 3)
        #expect(Self.windowed.position(atX: 152) == 9)
        var rightToLeft = Self.windowed
        rightToLeft.layoutDirection = .rightToLeft
        #expect(rightToLeft.position(atX: 10) == 9)
    }

    @Test("A row drawn inside a wider tap area counts a touch from its own left edge, in both directions")
    func rowInsideTapArea() {
        let leftToRight = PositionRow(width: 100, positions: 1...5, layoutDirection: .leftToRight, left: 12)
        #expect(leftToRight.position(atX: 12 + 5) == 1)
        #expect(leftToRight.position(atX: 12 + 95) == 5)
        let rightToLeft = PositionRow(width: 100, positions: 1...5, layoutDirection: .rightToLeft, left: 12)
        #expect(rightToLeft.position(atX: 12 + 95) == 1)
        #expect(rightToLeft.position(atX: 12 + 5) == 5)
        // The tap area beyond the row's left: the position at that end.
        #expect(rightToLeft.position(atX: 4) == 5)
    }

    /// The row and its touches are measured in one named space. Nothing off screen can send a real touch, so this
    /// draws where that space puts the leading position: if SwiftUI measured it from the right in right-to-left
    /// layouts, a touch on the leading star would land on the last one. A finger on a device is still worth a check.
    @Test(
        "The touch space is measured as the screen shows it, so a touch on the leading position lands on it",
        arguments: [LayoutDirection.leftToRight, .rightToLeft]
    )
    func touchSpaceIsTheScreens(direction: LayoutDirection) throws {
        let side: CGFloat = 20
        let inset: CGFloat = 12
        let landed = ComponentDirection.red
        // Five positions inset in the area that takes taps, as a rating's stars sit in theirs. The leading one is
        // drawn in the probe colour where a touch at its middle lands on position 1, and blue where it doesn't.
        let row = HStack(spacing: 0) {
            Color.clear
                .frame(width: side, height: side)
                .background {
                    GeometryReader { proxy in
                        let touch = proxy.frame(in: PositionInputLook.touchSpace).midX
                        let drawn = PositionRow(
                            width: side * 5,
                            positions: 1...5,
                            layoutDirection: direction,
                            left: inset
                        )
                        Color(drawn.position(atX: touch) == 1 ? landed : ComponentDirection.blue)
                    }
                }
            ForEach(0..<4, id: \.self) { _ in
                Color.clear.frame(width: side, height: side)
            }
        }
        .padding(.horizontal, inset)
        .coordinateSpace(PositionInputLook.touchSpace)
        .environment(\.layoutDirection, direction)
        let pixels = try #require(OffscreenDrawing.image(of: row, scale: 2).flatMap(Pixels.init))
        #expect(pixels.count(of: landed, inColumns: 0..<pixels.width) > 0, "\(direction)")
        #expect(pixels.count(of: ComponentDirection.blue, inColumns: 0..<pixels.width) == 0, "\(direction)")
    }

    @Test("A drag is undecided until it moves a quarter of a tap area, then scrubs or is ignored for good")
    func phases() {
        var sideways = PositionTouch(start: .zero, startingPosition: 3, row: Self.windowed)
        sideways.moved(by: CGSize(width: 3, height: 4))
        #expect(sideways.phase == .undecided)
        #expect(sideways.scrubbedPosition(atX: 90) == nil)
        sideways.moved(by: CGSize(width: HitArea.dragDistance, height: 2))
        #expect(sideways.phase == .scrubbing)
        sideways.moved(by: CGSize(width: 0, height: 80))
        #expect(sideways.phase == .scrubbing)
        #expect(sideways.scrubbedPosition(atX: 90) == 7)

        var upward = PositionTouch(start: .zero, startingPosition: 3, row: Self.windowed)
        upward.moved(by: CGSize(width: 2, height: -HitArea.dragDistance))
        #expect(upward.phase == .ignored)
        upward.moved(by: CGSize(width: 90, height: 0))
        #expect(upward.phase == .ignored)
        #expect(upward.scrubbedPosition(atX: 90) == nil)
    }

    /// A finger one dot right of the centre picked page 7, which moved the window to 4...10, so the next move picked
    /// 8, then 9, and the scrub ran away to the end under a finger that hadn't moved.
    @Test("A scrub maps every move onto the positions shown as it began, so a still finger keeps its page")
    func scrubKeepsItsRow() {
        var scrub = PositionScrub()
        let start = CGPoint(x: 70, y: 8)
        var page = 6
        for step in 1...5 {
            // The row the control draws now: its window follows the page the scrub has set.
            let shown = max(page - 3, 0)...min(page + 3, 11)
            let row = PositionRow(width: 140, positions: shown, layoutDirection: .leftToRight)
            let moved = scrub.moved(
                from: start,
                by: CGSize(width: 20, height: 0),
                toX: 90,
                current: page,
                row: row
            )
            #expect(moved == 7, "move \(step)")
            page = moved ?? page
        }
        let ended = scrub.ended(
            from: start,
            by: CGSize(width: 20, height: 0),
            atX: 90,
            current: page,
            row: PositionRow(width: 140, positions: 4...10, layoutDirection: .leftToRight)
        )
        #expect(ended == PositionScrub.Ended(from: 6, to: 7))
        #expect(scrub.touch == nil)
    }

    @Test("A drag that goes up or down first, as a scroll does, never sets a position and ends with none")
    func verticalDragIsTheScrollViews() {
        var scrub = PositionScrub()
        let start = CGPoint(x: 70, y: 8)
        for height in [12.0, 40, 120] {
            let moved = scrub.moved(
                from: start,
                by: CGSize(width: height / 3, height: height),
                toX: 70 + height / 3,
                current: 6,
                row: Self.windowed
            )
            #expect(moved == nil)
        }
        let ended = scrub.ended(
            from: start,
            by: CGSize(width: 40, height: 120),
            atX: 110,
            current: 6,
            row: Self.windowed
        )
        #expect(ended == nil)
    }

    /// A drag the system cancels never ends, so the next one began as a drag, from the old one's position.
    @Test("A drag that began somewhere else starts afresh, so a cancelled one never carries into it")
    func cancelledDragDoesNotCarry() {
        var scrub = PositionScrub()
        _ = scrub.moved(
            from: CGPoint(x: 10, y: 8),
            by: CGSize(width: 30, height: 0),
            toX: 40,
            current: 3,
            row: Self.windowed
        )
        #expect(scrub.touch?.phase == .scrubbing)
        // Cancelled: no end. The next drag goes down elsewhere, while the control is at 5.
        let next = scrub.moved(
            from: CGPoint(x: 100, y: 8),
            by: CGSize(width: 2, height: 1),
            toX: 102,
            current: 5,
            row: Self.windowed
        )
        #expect(next == nil)
        #expect(scrub.touch?.phase == .undecided)
        #expect(scrub.touch?.startingPosition == 5)
    }

    @Test("Every kit gesture tells a drag from a tap at the same distance: a quarter of the minimum tap area")
    func oneDragDistance() {
        #expect(HitArea.dragDistance == HitArea.minimumSize / 4)
    }

    @Test("An adjustable view's two actions are its own values")
    func adjustment() {
        let adjustment = ViewAccessibility.Adjustment(
            increment: StepDirection.increment,
            decrement: StepDirection.decrement
        )
        #expect(adjustment.increment.value(as: StepDirection.self) == .increment)
        #expect(adjustment.decrement.value(as: StepDirection.self) == .decrement)
    }
}
