import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// How a drag picks the thumb it moves, moves it with one finger or two, and ends.
extension RangeSliderTests {
    @Test("Touching thumbs, even both at a bound, part the way a drag goes: towards the lower bound the lower thumb")
    func touchingThumbsPart() throws {
        let scale = SliderScale(bounds: 0...10_000, step: 100)
        let range = HeldValue(10_000.0...10_000.0)
        let selection = RangeSliderSelection.range(range.binding)
        // Touching: the upper thumb, drawn over the lower, is the one grabbed.
        #expect(selection.thumb(forDragOf: .upper, movedBy: -0.1, in: scale, isAlone: true) == .lower)
        #expect(selection.thumb(forDragOf: .upper, movedBy: 0.1, in: scale, isAlone: true) == .upper)
        #expect(selection.thumb(forDragOf: .upper, movedBy: 0, in: scale, isAlone: true) == nil, "no direction yet")
        #expect(
            selection.thumb(forDragOf: .upper, movedBy: -0.1, in: scale, isAlone: false) == .upper,
            "with another finger on a thumb, each finger moves the thumb it went down on"
        )
        var drags = SliderDrags()
        let undecided = drags.drag(grabbed: .upper, movedBy: 0, selection: selection, scale: scale)
        #expect(undecided == nil)
        let picked = drags.drag(grabbed: .upper, movedBy: -0.25, selection: selection, scale: scale)
        let drag = try #require(picked)
        #expect(drag == SliderDrag(grabbed: .upper, thumb: .lower, startShare: 1))
        selection.set(drag.thumb, to: scale.value(atShare: drag.startShare - 0.25), in: scale)
        #expect(range.value == 7_500...10_000, "the lower thumb left the upper bound")
        // The same drag goes on moving the thumb it picked, though the thumbs no longer touch.
        let goesOn = drags.drag(grabbed: .upper, movedBy: -0.3, selection: selection, scale: scale)
        #expect(goesOn == drag)
        // Apart, or at the lower bound with a drag upwards, a drag moves the thumb it went down on.
        #expect(selection.thumb(forDragOf: .lower, movedBy: 0.1, in: scale, isAlone: true) == .lower)
        let atLowest = RangeSliderSelection.range(HeldValue(0.0...0.0).binding)
        #expect(atLowest.thumb(forDragOf: .upper, movedBy: 0.1, in: scale, isAlone: true) == .upper)
        let single = RangeSliderSelection.single(HeldValue(50.0).binding)
        #expect(single.thumb(forDragOf: .value, movedBy: 0, in: scale, isAlone: true) == .value)
    }

    /// Two fingers on a range's two thumbs shared one drag: each move of one started the other's drag again from where
    /// its thumb had got to, adding the finger's whole way again, so the thumbs ran ahead of the fingers.
    @Test("Two fingers on a range's two thumbs each move their own, and one lifting leaves the other's drag as it was")
    func twoFingers() throws {
        let scale = SliderScale(bounds: 0...10_000, step: 100)
        let range = HeldValue(2_000.0...8_000.0)
        let selection = RangeSliderSelection.range(range.binding)
        var drags = SliderDrags()
        // What the slider does with each report of a finger's way so far along the track.
        func move(_ grabbed: RangeSliderThumb, by share: Double) {
            guard let drag = drags.drag(grabbed: grabbed, movedBy: share, selection: selection, scale: scale) else {
                return
            }
            selection.set(drag.thumb, to: scale.value(atShare: drag.startShare + share), in: scale)
        }
        // The two fingers' reports come in turns, as two gestures' do.
        for report in 1...5 {
            move(.lower, by: 0.02 * Double(report))
            move(.upper, by: -0.02 * Double(report))
        }
        #expect(range.value == 3_000...7_000, "each thumb a tenth of the track from where its finger went down")
        #expect(drags.moves(.lower) && drags.moves(.upper))
        let ended = drags.end(grabbed: .lower)
        let lifted = try #require(ended)
        #expect(lifted.thumb == .lower)
        #expect(!drags.moves(.lower))
        move(.upper, by: -0.12)
        #expect(range.value == 3_000...6_800, "the upper thumb goes on from where its finger is")
    }

    @Test("A drag the system cancelled ends: it writes where the thumb settled, and the next drag starts from there")
    func cancelledDrag() throws {
        let log = ComponentLog()
        let range = HeldValue(2_000.0...8_000.0)
        let scale = SliderScale(bounds: 0...10_000, step: 100)
        let selection = RangeSliderSelection.range(range.binding)
        var drags = SliderDrags()
        let started = drags.drag(grabbed: .upper, movedBy: -0.2, selection: selection, scale: scale)
        let cancelled = try #require(started)
        #expect(cancelled.startShare == 0.8)
        selection.set(cancelled.thumb, to: scale.value(atShare: cancelled.startShare - 0.2), in: scale)
        let ended = drags.end(grabbed: .upper)
        #expect(ended == cancelled)
        selection.end(cancelled, isCancelled: true, in: scale, events: RangeSliderEvents(log: log.log))
        #expect(log.written == [
            LogCoverageTests.Written(.debug, "cancelled thumb=upper"),
            LogCoverageTests.Written(.info, "adjusted thumb=upper source=drag"),
            LogCoverageTests.Written(.debug, "settled lowerBand=1 upperBand=3")
        ])
        // Forgotten once it ends, the next drag starts from where the thumb is now: kept, it would measure the next
        // one from where it began, and the thumb would jump there.
        let restarted = drags.drag(grabbed: .upper, movedBy: 0.1, selection: selection, scale: scale)
        let next = try #require(restarted)
        #expect(next.startShare == 0.6)
    }

    @Test("A drag let go of writes where the thumb settled, without a cancellation")
    func releasedDrag() throws {
        let log = ComponentLog()
        let single = HeldValue(40.0)
        let scale = SliderScale(bounds: 0...100, step: 1)
        let selection = RangeSliderSelection.single(single.binding)
        let drag = try #require(selection.drag(grabbed: .value, movedBy: 0.1, in: scale, isAlone: true))
        selection.set(drag.thumb, to: scale.value(atShare: drag.startShare + 0.05), in: scale)
        selection.end(drag, isCancelled: false, in: scale, events: RangeSliderEvents(log: log.log))
        #expect(log.written == [
            LogCoverageTests.Written(.info, "adjusted thumb=value source=drag"),
            LogCoverageTests.Written(.debug, "settled band=2")
        ])
    }
}
