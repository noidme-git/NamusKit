import Foundation
import NamusKitNostr
import Testing

/// Deletion requests (NIP-09): what they name, in the tags NIP-09 spells, and the requests that can't be made.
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

    @Test func aDeletionThatNamesNothingIsRefused() {
        #expect(throws: NostrError.invalidDeletion) {
            try UnsignedEvent.deletion(kinds: [.textNote], by: alice.publicKey, createdAt: fixedNow)
        }
    }

    @Test func aDeletionOfADeletionIsRefused() throws {
        let earlier = try makeEvent(kind: .deletion)
        #expect(throws: NostrError.invalidDeletion) {
            try UnsignedEvent.deletion(of: [earlier.id], kinds: [.deletion], by: alice.publicKey, createdAt: fixedNow)
        }
    }

    @Test func aDeletionOfAnotherAuthorsAddressIsRefused() {
        let bobs = Event.Address(kind: 30402, author: bob.publicKey, identifier: "bike")!
        #expect(throws: NostrError.invalidDeletion) {
            try UnsignedEvent.deletion(addresses: [listing, bobs], by: alice.publicKey, createdAt: fixedNow)
        }
    }

    @Test func aSignedDeletionIsAnEventLikeAnyOther() throws {
        let deletion = try UnsignedEvent.deletion(addresses: [listing], by: alice.publicKey, createdAt: fixedNow)
            .signed(with: alice)

        #expect(try Event(parsing: Data(JSONEncoder().encode(deletion))) == deletion)
    }
}
