import Foundation
import NamusKitMedia
import Testing
@testable import NamusKitMediaUI

@MainActor
@Suite("Picking media")
struct MediaPickerModelTests {
    let first = makeItem("a")
    let second = makeItem("b")
    let third = makeItem("c")
    let fourth = makeItem("d")

    @Test("Picks join the end of the selection, numbered from 1 in the order they were picked")
    func order() {
        let picker = MediaPickerModel()
        #expect(picker.select(third) == nil)
        #expect(picker.select(first) == nil)
        #expect(picker.select(second) == nil)

        #expect(picker.selection == [third, first, second])
        #expect(picker.position(of: third.id) == 1)
        #expect(picker.position(of: first.id) == 2)
        #expect(picker.position(of: second.id) == 3)
        #expect(picker.position(of: fourth.id) == nil)
        #expect(picker.isSelected(first.id))
        #expect(picker.isSelected(fourth.id) == false)
        #expect(picker.remainingCount == 27)
        #expect(picker.isFull == false)
    }

    @Test("Taking an item out moves those after it up")
    func deselect() {
        let picker = MediaPickerModel(selection: [first, second, third])
        picker.deselect(first.id)
        #expect(picker.selection == [second, third])
        #expect(picker.position(of: second.id) == 1)
        #expect(picker.position(of: third.id) == 2)
        #expect(picker.isSelected(first.id) == false)
        picker.deselect(first.id)
        #expect(picker.selection == [second, third])
    }

    @Test("Picking an item picked already keeps its place")
    func again() {
        let picker = MediaPickerModel(selection: [first, second])
        #expect(picker.select(first) == nil)
        #expect(picker.selection == [first, second])
    }

    @Test("A tap picks an item that isn't picked, and takes out one that is")
    func toggle() {
        let picker = MediaPickerModel()
        #expect(picker.toggle(first) == nil)
        #expect(picker.toggle(second) == nil)
        #expect(picker.toggle(first) == nil)
        #expect(picker.selection == [second])
    }

    @Test("A full selection turns a pick away, says why until the next change, and takes it once there's room")
    func full() {
        let picker = MediaPickerModel(limits: SelectionLimits(maximumCount: 2), selection: [first, second])
        #expect(picker.isFull)
        #expect(picker.remainingCount == 0)

        #expect(picker.select(third) == .limitReached(maximumCount: 2))
        #expect(picker.refusal == .limitReached(maximumCount: 2))
        #expect(picker.selection == [first, second])
        #expect(picker.toggle(third) == .limitReached(maximumCount: 2))

        picker.deselect(first.id)
        #expect(picker.refusal == nil)
        #expect(picker.select(third) == nil)
        #expect(picker.selection == [second, third])
    }

    @Test("With room for one, a pick takes the place of the one picked")
    func single() {
        let picker = MediaPickerModel(limits: SelectionLimits(maximumCount: 1))
        picker.select(first)
        #expect(picker.select(second) == nil)
        #expect(picker.selection == [second])
        #expect(picker.position(of: second.id) == 1)
        #expect(picker.isSelected(first.id) == false)
        #expect(picker.refusal == nil)
    }

    @Test("An item the limits don't allow stays out, and says why")
    func limits() {
        let limits = SelectionLimits(kinds: [.photo, .video], maximumByteCount: 1_000, maximumDuration: .seconds(30))
        let picker = MediaPickerModel(limits: limits)
        #expect(picker.select(makeItem("voice", kind: .voiceNote)) == .unsupportedKind)
        #expect(picker.select(makeItem("big", byteCount: 1_001)) == .tooLarge(maximumByteCount: 1_000))
        let long = makeItem("long", kind: .video, duration: .seconds(31))
        #expect(picker.select(long) == .tooLong(maximumDuration: .seconds(30)))
        #expect(picker.select(makeItem("hidden", isConcealed: true)) == .concealed)
        #expect(picker.refusal == .concealed)
        #expect(picker.selection.isEmpty)

        #expect(picker.select(makeItem("unknown", kind: .video, duration: nil, byteCount: nil)) == nil)
        #expect(picker.refusal == nil)
        #expect(picker.selection.count == 1)
    }

    @Test("A refusal stays until it's dismissed")
    func dismissRefusal() {
        let picker = MediaPickerModel(limits: SelectionLimits(kinds: [.photo]))
        picker.select(makeItem("video", kind: .video))
        #expect(picker.refusal == .unsupportedKind)
        picker.dismissRefusal()
        #expect(picker.refusal == nil)
        picker.dismissRefusal()
        #expect(picker.refusal == nil)
    }

    @Test("Moving picked items renumbers them, as a list's reordering reports it")
    func move() {
        let picker = MediaPickerModel(selection: [first, second, third, fourth])
        picker.move(fromOffsets: IndexSet(integer: 0), toOffset: 4)
        #expect(picker.selection == [second, third, fourth, first])
        #expect(picker.position(of: first.id) == 4)
        picker.move(fromOffsets: IndexSet([2, 3]), toOffset: 0)
        #expect(picker.selection == [fourth, first, second, third])
        #expect(picker.position(of: fourth.id) == 1)
    }

    @Test("Offsets outside the selection move nothing")
    func badMove() {
        let picker = MediaPickerModel(selection: [first, second])
        picker.move(fromOffsets: IndexSet(integer: 2), toOffset: 0)
        picker.move(fromOffsets: IndexSet(integer: 0), toOffset: 3)
        picker.move(fromOffsets: IndexSet(integer: 0), toOffset: -1)
        picker.move(fromOffsets: IndexSet(), toOffset: 1)
        #expect(picker.selection == [first, second])
    }

    @Test("Everything can be taken out at once")
    func deselectAll() {
        let picker = MediaPickerModel(selection: [first, second])
        picker.deselectAll()
        #expect(picker.selection.isEmpty)
        #expect(picker.position(of: first.id) == nil)
        picker.deselectAll()
        #expect(picker.selection.isEmpty)
    }

    @Test("Finishing hands over the picks in order, and empties the selection")
    func finish() {
        let picker = MediaPickerModel()
        picker.select(second)
        picker.select(first)
        #expect(picker.finish() == [second, first])
        #expect(picker.selection.isEmpty)
        #expect(picker.isSelected(second.id) == false)
        #expect(picker.finish().isEmpty)
    }

    @Test("Items picked already that don't fit, repeat another, or come past the count are left out")
    func initialSelection() {
        let limits = SelectionLimits(maximumCount: 2, kinds: [.photo])
        let picker = MediaPickerModel(
            limits: limits,
            selection: [
                makeItem("hidden", isConcealed: true), first, makeItem("video", kind: .video), first, second, third
            ]
        )
        #expect(picker.selection == [first, second])
        #expect(picker.position(of: second.id) == 2)
    }

    @Test("New limits let go of the picks that no longer fit, and of the latest past the count")
    func newLimits() {
        let video = makeItem("video", kind: .video)
        let picker = MediaPickerModel(selection: [first, video, second, third])
        picker.limits = SelectionLimits(maximumCount: 2, kinds: [.photo])
        #expect(picker.selection == [first, second])
        #expect(picker.position(of: second.id) == 2)
        #expect(picker.isFull)

        picker.limits = SelectionLimits(maximumCount: 5, kinds: [.photo])
        #expect(picker.selection == [first, second])
        #expect(picker.remainingCount == 3)
    }
}
