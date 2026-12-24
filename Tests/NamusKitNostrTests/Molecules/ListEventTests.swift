import Foundation
import NamusKitNostr
import Testing

/// Lists (NIP-51): public items in the tags, private ones sealed to the owner's own key, opened only as the owner's
/// own list, and refused when another key wrote them or their sealed part was changed.
@Suite(.timeLimit(.minutes(1)))
struct ListEventTests {
    let listing = Event.Address(kind: 30402, author: bob.publicKey, identifier: "bike")!
    let other = Event.Address(kind: 30402, author: bob.publicKey, identifier: "lamp")!

    @Test func privateItemsAreSealedToTheOwnerAndOpenOnlyForThem() async throws {
        let list = ListEvent(kind: .bookmarks, privateItems: [.address(listing), .address(other)])

        let unsigned = try await list.event(sealedBy: alice, createdAt: fixedNow)
        let event = try await alice.sign(unsigned)

        #expect(event.kind.rawValue == 10003)
        #expect(event.author == alice.publicKey)
        #expect(event.tags.isEmpty)
        #expect(!event.content.contains(listing.tagValue))
        #expect(!event.content.contains("bike"))
        let opened = try await ListEvent(opening: event, with: alice)
        #expect(opened == list)
        #expect(opened.privateItems.map(\.fields) == [["a", listing.tagValue], ["a", other.tagValue]])
    }

    @Test func publicItemsStayInTheTagsAsTheyAre() async throws {
        let list = ListEvent(
            kind: .bookmarks,
            publicItems: [Event.Tag("t", ["bicycles"]), .address(other, relay: relayURL)],
            privateItems: [.address(listing)]
        )

        let event = try await alice.sign(try await list.event(sealedBy: alice, createdAt: fixedNow))

        #expect(event.tags.map(\.fields) == [["t", "bicycles"], ["a", other.tagValue, relayURL.absoluteString]])
        #expect(try await ListEvent(opening: event, with: alice) == list)
    }

    @Test func aListWithNoPrivateItemsHasNoContent() async throws {
        let list = ListEvent(kind: .bookmarks, publicItems: [.address(listing)])

        let unsigned = try await list.event(sealedBy: alice, createdAt: fixedNow)

        #expect(unsigned.content.isEmpty)
        #expect(try await ListEvent(opening: try alice.sign(unsigned), with: alice) == list)
    }

    @Test func anotherKeysListIsRefused() async throws {
        let list = ListEvent(kind: .bookmarks, privateItems: [.address(listing)])
        let theirs = try await bob.sign(try await list.event(sealedBy: bob, createdAt: fixedNow))
        await #expect(throws: NostrError.authorMismatch) {
            try await ListEvent(opening: theirs, with: alice)
        }

        // Even one whose private part another key sealed for this one isn't this key's list.
        let sealedForAlice = try ConversationKey(privateKey: bob, publicKey: alice.publicKey)
            .seal(#"[["a","\#(listing.tagValue)"]]"#)
        let planted = try makeEvent(sealedForAlice, by: bob, kind: .bookmarks)
        await #expect(throws: NostrError.authorMismatch) {
            try await ListEvent(opening: planted, with: alice)
        }
    }

    @Test func aListWhoseSealedPartWasChangedIsRefused() async throws {
        let sealed = try await ListEvent(kind: .bookmarks, privateItems: [.address(listing)])
            .event(sealedBy: alice, createdAt: fixedNow).content
        var bytes = try #require(Data(base64Encoded: sealed))
        bytes[bytes.count / 2] ^= 0x01
        let tampered = try makeEvent(bytes.base64EncodedString(), kind: .bookmarks)

        await #expect(throws: NostrError.authenticationFailed) {
            try await ListEvent(opening: tampered, with: alice)
        }
    }

    @Test func aSealedPartThatIsntTagsIsRefused() async throws {
        let toSelf = try ConversationKey(privateKey: alice, publicKey: alice.publicKey)
        for text in [#"{"a":"b"}"#, "[[]]", #"[["a",1]]"#, "not JSON"] {
            let event = try makeEvent(try toSelf.seal(text), kind: .bookmarks)
            await #expect(throws: NostrError.malformedEvent, "\(text)") {
                try await ListEvent(opening: event, with: alice)
            }
        }
    }

    @Test func aSignerSealsAndOpensForItsOwnKey() async throws {
        let sealed = try await alice.seal("hello", for: bob.publicKey)

        #expect(try await bob.open(sealed, from: alice.publicKey) == "hello")
        await #expect(throws: NostrError.authenticationFailed) {
            try await alice.open(sealed, from: alice.publicKey)
        }
    }
}
