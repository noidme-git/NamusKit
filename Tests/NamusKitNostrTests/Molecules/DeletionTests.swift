import Foundation
import NamusKitNostr
import Testing

/// Deletion requests (NIP-09): what they name, in the tags NIP-09 spells, and what a reader takes from them.
/// `DeletionRulesTests` has the requests that can't be made.
struct DeletionTests {
    let listing = Event.Address(kind: 30402, author: alice.publicKey, identifier: "bike")!

    @Test func aDeletionNamesEventsByIDAndAddressesWithTheirKinds() throws {
        let note = try makeEvent("old words")
        let deletion = try UnsignedEvent.deletion(
            of: [note.id],
            kinds: [.textNote],
            addresses: [listing],
            by: alice.publicKey,
            reason: "sold",
            createdAt: fixedNow
        )

        #expect(deletion.kind == .deletion)
        #expect(deletion.kind.rawValue == 5)
        #expect(deletion.author == alice.publicKey)
        #expect(deletion.content == "sold")
        #expect(deletion.createdAt == fixedNow)
        #expect(deletion.tags.map(\.fields) == [
            ["e", note.id.hexEncodedString()],
            ["a", "30402:\(alice.publicKey.hexEncodedString()):bike"],
            ["k", "1"],
            ["k", "30402"]
        ])
    }

    @Test func eachTargetAndKindIsNamedOnceInAFixedOrder() throws {
        let first = try makeEvent("first")
        let second = try makeEvent("second")
        let deletion = try UnsignedEvent.deletion(
            of: [second.id, first.id, second.id],
            kinds: [30402, .textNote],
            addresses: [listing, listing],
            by: alice.publicKey,
            createdAt: fixedNow
        )

        #expect(deletion.tags.map(\.fields) == [
            ["e", second.id.hexEncodedString()],
            ["e", first.id.hexEncodedString()],
            ["a", listing.tagValue],
            ["k", "1"],
            ["k", "30402"]
        ])
        #expect(deletion.content.isEmpty)
    }

    @Test func aSignedDeletionIsAnEventLikeAnyOther() throws {
        let deletion = try UnsignedEvent.deletion(addresses: [listing], by: alice.publicKey, createdAt: fixedNow)
            .signed(with: alice)

        #expect(try Event(parsing: Data(JSONEncoder().encode(deletion))) == deletion)
    }

    // MARK: Reading what a deletion names

    @Test func aDeletionByIDNamesTheEventsInItsETags() throws {
        let first = try makeEvent("first")
        let second = try makeEvent("second")
        let deletion = try makeEvent("", kind: .deletion, tags: [
            .event(first.id), .event(second.id, relay: relayURL), .event(first.id), .kind(.textNote)
        ])

        let targets = try #require(deletion.deletionTargets)
        #expect(targets.ids == [first.id, second.id])
        #expect(targets.addresses.isEmpty)
    }

    @Test func aDeletionByAddressNamesTheAddressesInItsATags() throws {
        let other = try #require(Event.Address(kind: 10003, author: alice.publicKey))
        let deletion = try makeEvent("", kind: .deletion, tags: [
            .address(listing), .address(other, relay: relayURL), .kind(30402), .kind(10003)
        ])

        let targets = try #require(deletion.deletionTargets)
        #expect(targets.ids.isEmpty)
        #expect(targets.addresses == [listing, other])
    }

    @Test func aDeletionByIDAndAddressNamesBoth() throws {
        let note = try makeEvent("old words")
        let deletion = try UnsignedEvent.deletion(
            of: [note.id], kinds: [.textNote], addresses: [listing], by: alice.publicKey, createdAt: fixedNow
        ).signed(with: alice)

        let targets = try #require(deletion.deletionTargets)
        #expect(targets.ids == [note.id])
        #expect(targets.addresses == [listing])
    }

    @Test func anAddressOfAnotherAuthorsAndATagThatNamesNothingAreLeftOut() throws {
        let note = try makeEvent("old words")
        let bobs = try #require(Event.Address(kind: 30402, author: bob.publicKey, identifier: "bike"))
        let deletion = try makeEvent("", kind: .deletion, tags: [
            .event(note.id), .address(bobs), Event.Tag("e", ["not an id"]), Event.Tag("a", ["30402:nobody:bike"]),
            Event.Tag("e"), .kind(.textNote), .kind(30402)
        ])

        let targets = try #require(deletion.deletionTargets)
        #expect(targets.ids == [note.id])
        #expect(targets.addresses.isEmpty)
    }

    @Test func anUnsignedDeletionNamesItsTargetsBeforeItsSigned() throws {
        let note = try makeEvent("old words")
        let unsigned = try UnsignedEvent.deletion(
            of: [note.id], kinds: [.textNote], addresses: [listing], by: alice.publicKey, createdAt: fixedNow
        )

        let targets = try #require(unsigned.deletionTargets)
        #expect(targets.ids == [note.id])
        #expect(targets.addresses == [listing])
        #expect(try unsigned.signed(with: alice).deletionTargets?.addresses == targets.addresses)
        #expect(UnsignedEvent(author: alice.publicKey, kind: .textNote, createdAt: fixedNow).deletionTargets == nil)
    }

    @Test func anEventOfAnotherKindNamesNoTargets() throws {
        let note = try makeEvent("old words")
        let reply = try makeEvent("a reply", tags: [.event(note.id), .address(listing)])

        #expect(reply.deletionTargets == nil)
    }
}
