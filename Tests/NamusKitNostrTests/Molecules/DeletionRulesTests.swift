import Foundation
import NamusKitNostr
import Testing

/// The deletion requests (NIP-09) the builder refuses to make: one that names nothing, one that names a deletion,
/// which would bring back what that deletion took down, one that names another author's address, and one that names
/// no kind, which relays that ask for `k` tags refuse.
struct DeletionRulesTests {
    let listing = Event.Address(kind: 30402, author: alice.publicKey, identifier: "bike")!

    @Test func aDeletionThatNamesNothingIsRefused() {
        #expect(throws: NostrError.invalidDeletion) {
            try UnsignedEvent.deletion(kinds: [.textNote], by: alice.publicKey, createdAt: fixedNow)
        }
    }

    @Test(arguments: [[Event.Kind.deletion], [.textNote, .deletion]])
    func aDeletionOfADeletionIsRefused(kinds: Set<Event.Kind>) throws {
        let earlier = try makeEvent(kind: .deletion)
        #expect(throws: NostrError.invalidDeletion) {
            try UnsignedEvent.deletion(of: [earlier.id], kinds: kinds, by: alice.publicKey, createdAt: fixedNow)
        }
    }

    @Test func aDeletionOfAnotherAuthorsAddressIsRefused() {
        let bobs = Event.Address(kind: 30402, author: bob.publicKey, identifier: "bike")!
        #expect(throws: NostrError.invalidDeletion) {
            try UnsignedEvent.deletion(addresses: [listing, bobs], by: alice.publicKey, createdAt: fixedNow)
        }
    }

    @Test func aDeletionByIDThatNamesNoKindIsRefused() throws {
        let note = try makeEvent("old words")
        #expect(throws: NostrError.invalidDeletion) {
            try UnsignedEvent.deletion(of: [note.id], by: alice.publicKey, createdAt: fixedNow)
        }
    }

    @Test func aDeletionByIDAndAddressNamesTheAddresssKind() throws {
        let version = try makeEvent(kind: 30402, tags: [.identifier("bike")])
        let deletion = try UnsignedEvent.deletion(
            of: [version.id], addresses: [listing], by: alice.publicKey, createdAt: fixedNow
        )

        #expect(deletion.tags(named: "k").map(\.fields) == [["k", "30402"]])
    }
}
