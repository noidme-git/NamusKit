import SwiftUI
import Testing
@testable import NamusKitUI

/// How a row of positions, such as a rating's stars or a page indicator's dots, turns a touch, an arrow key and a step
/// into a position, in both layout directions; and the adjustment VoiceOver's swipes run.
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

    @Test("A touch is a tap until the finger moves eight points, then a drag for good")
    func tapOrDrag() {
        var touch = PositionTouch(startingPosition: 3)
        touch.moved(by: CGSize(width: 3, height: 4))
        #expect(!touch.isDrag)
        touch.moved(by: CGSize(width: 6, height: 6))
        #expect(touch.isDrag)
        touch.moved(by: .zero)
        #expect(touch.isDrag)
        #expect(touch.startingPosition == 3)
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
