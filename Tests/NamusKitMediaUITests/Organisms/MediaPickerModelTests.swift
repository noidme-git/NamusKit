import Foundation
import NamusKitMedia
import Testing
@testable import NamusKitMediaUI

@MainActor
@Suite("Picking media")
struct MediaPickerModelTests {
    let a = makeItem("a")
    let b = makeItem("b")
    let c = makeItem("c")
    let d = makeItem("d")

    @Test("Picks join the end of the selection, numbered from 1 in the order they were picked")
    func order() {
        let picker = MediaPickerModel()
        #expect(picker.select(c) == nil)
        #expect(picker.select(a) == nil)
        #expect(picker.select(b) == nil)

        #expect(picker.selection == [c, a, b])
        #expect(picker.position(of: c.id) == 1)
        #expect(picker.position(of: a.id) == 2)
        #expect(picker.position(of: b.id) == 3)
        #expect(picker.position(of: d.id) == nil)
        #expect(picker.isSelected(a.id))
        #expect(picker.isSelected(d.id) == false)
        #expect(picker.remainingCount == 27)
        #expect(picker.isFull == false)
    }

    @Test("Taking an item out moves those after it up")
    func deselect() {
        let picker = MediaPickerModel(selection: [a, b, c])
        picker.deselect(a.id)
        #expect(picker.selection == [b, c])
        #expect(picker.position(of: b.id) == 1)
        #expect(picker.position(of: c.id) == 2)
        #expect(picker.isSelected(a.id) == false)
        picker.deselect(a.id)
        #expect(picker.selection == [b, c])
    }

    @Test("Picking an item picked already keeps its place")
    func again() {
        let picker = MediaPickerModel(selection: [a, b])
        #expect(picker.select(a) == nil)
        #expect(picker.selection == [a, b])
    }

    @Test("A tap picks an item that isn't picked, and takes out one that is")
    func toggle() {
        let picker = MediaPickerModel()
        #expect(picker.toggle(a) == nil)
        #expect(picker.toggle(b) == nil)
        #expect(picker.toggle(a) == nil)
        #expect(picker.selection == [b])
    }

    @Test("A full selection turns a pick away, says why until the next change, and takes it once there's room")
    func full() {
        let picker = MediaPickerModel(limits: SelectionLimits(maximumCount: 2), selection: [a, b])
        #expect(picker.isFull)
        #expect(picker.remainingCount == 0)

        #expect(picker.select(c) == .limitReached(maximumCount: 2))
        #expect(picker.refusal == .limitReached(maximumCount: 2))
        #expect(picker.selection == [a, b])
        #expect(picker.toggle(c) == .limitReached(maximumCount: 2))

        picker.deselect(a.id)
        #expect(picker.refusal == nil)
        #expect(picker.select(c) == nil)
        #expect(picker.selection == [b, c])
    }

    @Test("With room for one, a pick takes the place of the one picked")
    func single() {
        let picker = MediaPickerModel(limits: SelectionLimits(maximumCount: 1))
        picker.select(a)
        #expect(picker.select(b) == nil)
        #expect(picker.selection == [b])
        #expect(picker.position(of: b.id) == 1)
        #expect(picker.isSelected(a.id) == false)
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
        let picker = MediaPickerModel(selection: [a, b, c, d])
        picker.move(fromOffsets: IndexSet(integer: 0), toOffset: 4)
        #expect(picker.selection == [b, c, d, a])
        #expect(picker.position(of: a.id) == 4)
        picker.move(fromOffsets: IndexSet([2, 3]), toOffset: 0)
        #expect(picker.selection == [d, a, b, c])
        #expect(picker.position(of: d.id) == 1)
    }

    @Test("Offsets outside the selection move nothing")
    func badMove() {
        let picker = MediaPickerModel(selection: [a, b])
        picker.move(fromOffsets: IndexSet(integer: 2), toOffset: 0)
        picker.move(fromOffsets: IndexSet(integer: 0), toOffset: 3)
        picker.move(fromOffsets: IndexSet(integer: 0), toOffset: -1)
        picker.move(fromOffsets: IndexSet(), toOffset: 1)
        #expect(picker.selection == [a, b])
    }

    @Test("Everything can be taken out at once")
    func deselectAll() {
        let picker = MediaPickerModel(selection: [a, b])
        picker.deselectAll()
        #expect(picker.selection.isEmpty)
        #expect(picker.position(of: a.id) == nil)
        picker.deselectAll()
        #expect(picker.selection.isEmpty)
    }

    @Test("Finishing hands over the picks in order, and empties the selection")
    func finish() {
        let picker = MediaPickerModel()
        picker.select(b)
        picker.select(a)
        #expect(picker.finish() == [b, a])
        #expect(picker.selection.isEmpty)
        #expect(picker.isSelected(b.id) == false)
        #expect(picker.finish().isEmpty)
    }

    @Test("Items picked already that don't fit, repeat another, or come past the count are left out")
    func initialSelection() {
        let limits = SelectionLimits(maximumCount: 2, kinds: [.photo])
        let picker = MediaPickerModel(
            limits: limits,
            selection: [makeItem("hidden", isConcealed: true), a, makeItem("video", kind: .video), a, b, c]
        )
        #expect(picker.selection == [a, b])
        #expect(picker.position(of: b.id) == 2)
    }

    @Test("New limits let go of the picks that no longer fit, and of the latest past the count")
    func newLimits() {
        let video = makeItem("video", kind: .video)
        let picker = MediaPickerModel(selection: [a, video, b, c])
        picker.limits = SelectionLimits(maximumCount: 2, kinds: [.photo])
        #expect(picker.selection == [a, b])
        #expect(picker.position(of: b.id) == 2)
        #expect(picker.isFull)

        picker.limits = SelectionLimits(maximumCount: 5, kinds: [.photo])
        #expect(picker.selection == [a, b])
        #expect(picker.remainingCount == 3)
    }
}
