import Foundation
@testable import NamusKitNostr
import Testing

/// An event's expiry (NIP-40): the date its expiration tag gives, and whether it has passed.
struct ExpirationTests {
    @Test func anEventWithoutAnExpirationTagNeverExpires() throws {
        let note = try makeEvent()
        #expect(note.expirationDate == nil)
        #expect(note.isExpired(at: .distantFuture) == false)
    }

    @Test("The date an expiration tag is made with is read back, in whole seconds")
    func theTagsDateIsReadBack() throws {
        let note = try makeEvent(tags: [.expiration(fixedNow.addingTimeInterval(3_600.75))])
        #expect(note.expirationDate == fixedNow.addingTimeInterval(3_600))
    }

    @Test("An event has expired from its expiration date on, and not before")
    func anEventExpiresAtItsDate() throws {
        let expiry = fixedNow.addingTimeInterval(60)
        let note = try makeEvent(tags: [.expiration(expiry)])
        #expect(note.isExpired(at: expiry.addingTimeInterval(-1)) == false)
        #expect(note.isExpired(at: expiry))
        #expect(note.isExpired(at: expiry.addingTimeInterval(1)))
    }

    @Test(
        "An expiration that isn't a time in whole seconds, in decimal digits alone, counts as none",
        arguments: [[], [""], ["soon"], ["-60"], ["+1700000000"], ["1700000000.5"], [" 1700000000"], ["1.7e9"],
                    ["99999999999999999999"]]
    )
    func anUnreadableExpirationCountsAsNone(values: [String]) throws {
        let note = try makeEvent(tags: [Event.Tag("expiration", values)])
        #expect(note.expirationDate == nil)
        #expect(note.isExpired(at: .distantFuture) == false)
        #expect(note.expiration == .unreadable)
    }

    @Test("A time beyond any an event's own date can hold is still a time")
    func aFarTimeIsReadable() throws {
        let note = try makeEvent(tags: [Event.Tag("expiration", ["9007199254740992"])])
        #expect(note.expirationDate == Date(timeIntervalSince1970: 9_007_199_254_740_992))
    }

    @Test("Only the first expiration tag counts")
    func onlyTheFirstTagCounts() throws {
        let first = fixedNow.addingTimeInterval(60)
        let note = try makeEvent(tags: [.expiration(first), .expiration(fixedNow.addingTimeInterval(-60))])
        #expect(note.expirationDate == first)
        let unreadableFirst = try makeEvent(tags: [Event.Tag("expiration", ["soon"]), .expiration(first)])
        #expect(unreadableFirst.expirationDate == nil)
    }

    @Test func anEventWithoutAnExpirationTagHasNoneToRead() throws {
        #expect(try makeEvent().expiration == .absent)
        #expect(try makeEvent(tags: [.expiration(fixedNow)]).expiration == .date(fixedNow))
    }
}
