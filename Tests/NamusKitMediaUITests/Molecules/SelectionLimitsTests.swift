import NamusKitMedia
import Testing
@testable import NamusKitMediaUI

@Suite("What a picker takes")
struct SelectionLimitsTests {
    @Test("By default, up to 30 photos and videos of any size or length")
    func defaults() {
        let limits = SelectionLimits()
        #expect(limits.maximumCount == 30)
        #expect(limits.kinds == [.photo, .video])
        #expect(limits.maximumByteCount == nil)
        #expect(limits.maximumDuration == nil)
        #expect(limits.refusal(of: makeItem("photo", byteCount: .max)) == nil)
        #expect(limits.refusal(of: makeItem("video", kind: .video, duration: .seconds(36_000))) == nil)
    }

    @Test("A kind the picker doesn't take stays out")
    func kinds() {
        let limits = SelectionLimits(kinds: [.photo])
        #expect(limits.refusal(of: makeItem("video", kind: .video)) == .unsupportedKind)
        #expect(SelectionLimits().refusal(of: makeItem("voice", kind: .voiceNote)) == .unsupportedKind)
        #expect(SelectionLimits(kinds: []).refusal(of: makeItem("photo")) == .unsupportedKind)
    }

    @Test("An item over the size or length stays out, with the limit; one at it is taken")
    func sizeAndLength() {
        let limits = SelectionLimits(maximumByteCount: 1_000, maximumDuration: .seconds(60))
        #expect(limits.refusal(of: makeItem("big", byteCount: 1_001)) == .tooLarge(maximumByteCount: 1_000))
        #expect(limits.refusal(of: makeItem("fits", byteCount: 1_000)) == nil)
        let long = makeItem("long", kind: .video, duration: .milliseconds(60_001))
        #expect(limits.refusal(of: long) == .tooLong(maximumDuration: .seconds(60)))
        #expect(limits.refusal(of: makeItem("minute", kind: .video, duration: .seconds(60))) == nil)
    }

    @Test("An item whose size or length isn't known passes those limits")
    func unknown() {
        let limits = SelectionLimits(maximumByteCount: 1_000, maximumDuration: .seconds(60))
        #expect(limits.refusal(of: makeItem("unknown", kind: .video, duration: nil, byteCount: nil)) == nil)
    }

    @Test("A concealed item never passes, before any other limit")
    func concealed() {
        let limits = SelectionLimits(kinds: [.photo])
        #expect(limits.refusal(of: makeItem("hidden", isConcealed: true)) == .concealed)
        #expect(limits.refusal(of: makeItem("hidden", kind: .voiceNote, isConcealed: true)) == .concealed)
    }

    @Test("Each refusal has a name of its own for logs")
    func refusalNames() {
        let refusals: [SelectionRefusal] = [
            .limitReached(maximumCount: 1), .unsupportedKind, .tooLarge(maximumByteCount: 1),
            .tooLong(maximumDuration: .seconds(1)), .concealed,
        ]
        #expect(Set(refusals.map(\.logName)).count == refusals.count)
    }
}
