import Foundation
import NamusKitNostr
import NamusKitTesting
import Testing

/// Lists (NIP-51): items of each kind as their tags, public ones in the tags and private ones sealed to the owner's
/// own key, read and written again without losing a tag, opened only as the owner's own list, and refused when another
/// key wrote them or their sealed part was changed; and read without opening, for their public items alone.
@Suite(.timeLimit(.minutes(1)))
struct ListEventTests {
    let listing = Event.Address(kind: 30402, author: bob.publicKey, identifier: "bike")!
    let other = Event.Address(kind: 30402, author: bob.publicKey, identifier: "lamp")!
    let thread = UnsignedEvent(author: bob.publicKey, kind: .textNote, content: "A thread", createdAt: fixedNow).id
    let owner = LocalSigner(alice)
    let stranger = LocalSigner(bob)

    /// `list` sealed and signed by the owner.
    func signed(_ list: ListEvent) async throws -> Event {
        try await list.unsigned(sealedBy: owner, createdAt: fixedNow).signed(by: owner)
    }

    // MARK: Items

    @Test func eachItemIsWrittenAsItsTagAndReadBackFromIt() throws {
        let key = bob.publicKey.hexEncodedString()
        let pairs: [(ListEvent.Item, [String])] = [
            (.person(bob.publicKey), ["p", key]),
            (.event(thread), ["e", thread.hexEncodedString()]),
            (.address(listing), ["a", "30402:\(key):bike"]),
            (.topic("bicycles"), ["t", "bicycles"]),
            (.word("free bike"), ["word", "free bike"]),
            (.other(Event.Tag("r", ["https://example.com"])), ["r", "https://example.com"])
        ]
        for (item, fields) in pairs {
            #expect(item.tag.fields == fields)
            #expect(ListEvent.Item(try Event.Tag(fields: fields)) == item)
        }
    }

    @Test(
        "A tag that isn't exactly one item's is another tag, kept as it is",
        arguments: [
            ["p", bob.publicKey.hexEncodedString(), "wss://relay.example.com"],
            ["p", bob.publicKey.hexEncodedString().uppercased()],
            ["p", "not-a-key"],
            ["p"],
            ["e", String(repeating: "ab", count: 32), "wss://relay.example.com", "root"],
            ["a", "not-an-address"],
            ["a", "30402:\(bob.publicKey.hexEncodedString()):bike", "", "1800000000"],
            ["t", ""],
            ["word", ""],
            ["word", "free", "bike"],
            ["emoji", "bike", "https://example.com/bike.png"]
        ]
    )
    func aTagThatIsntExactlyAnItemsIsKept(fields: [String]) throws {
        let tag = try Event.Tag(fields: fields)
        #expect(ListEvent.Item(tag) == .other(tag))
        #expect(ListEvent.Item(tag).tag == tag)
    }

    // MARK: Whom and what an item names

    @Test func aPersonNamesTheirKeyAndAnEventItsID() {
        #expect(ListEvent.Item.person(bob.publicKey).person == bob.publicKey)
        #expect(ListEvent.Item.person(bob.publicKey).eventID == nil)
        #expect(ListEvent.Item.event(thread).eventID == thread)
        #expect(ListEvent.Item.event(thread).person == nil)
    }

    @Test(
        "A p or e tag with more after it, such as a relay and a name, names its person or event and is kept as it is",
        arguments: [
            ["p", bob.publicKey.hexEncodedString(), "wss://relay.example.com", "Bob"],
            ["p", bob.publicKey.hexEncodedString(), ""],
            ["e", String(repeating: "ab", count: 32), "wss://relay.example.com", "root"],
            ["e", String(repeating: "ab", count: 32), "", "reply", bob.publicKey.hexEncodedString()]
        ]
    )
    func aTagWithMoreAfterItNamesWhatItBeginsWith(fields: [String]) throws {
        let tag = try Event.Tag(fields: fields)
        let item = ListEvent.Item(tag)

        #expect(item == .other(tag))
        #expect(item.person?.hexEncodedString() == (tag.name == "p" ? fields[1] : nil))
        #expect(item.eventID?.hexEncodedString() == (tag.name == "e" ? fields[1] : nil))
    }

    @Test(
        "A tag that doesn't begin with a person's or an event's own tag names neither",
        arguments: [
            ["p", bob.publicKey.hexEncodedString().uppercased(), "wss://relay.example.com"],
            ["p", "not-a-key", "wss://relay.example.com"],
            ["p"],
            ["P", bob.publicKey.hexEncodedString()],
            ["e", "not-an-id", "wss://relay.example.com"],
            ["E", String(repeating: "ab", count: 32)],
            ["q", String(repeating: "ab", count: 32)],
            ["a", "30402:\(bob.publicKey.hexEncodedString()):bike"],
            ["word", "free bike"]
        ]
    )
    func aTagThatBeginsWithNoPersonOrEventNamesNeither(fields: [String]) throws {
        let item = ListEvent.Item(try Event.Tag(fields: fields))

        #expect(item.person == nil)
        #expect(item.eventID == nil)
    }

    @Test func publicAndPrivateItemsOfEveryKindRoundTrip() async throws {
        let list = ListEvent(
            kind: .muteList,
            publicItems: [.person(bob.publicKey), .topic("spoilers"), .word("free bike"), .event(thread)],
            privateItems: [.person(PrivateKey().publicKey), .address(listing), .other(Event.Tag("r", ["a", "b"]))]
        )

        let event = try await signed(list)

        #expect(event.kind.rawValue == 10000)
        #expect(event.tags == list.publicItems.map(\.tag))
        #expect(!event.content.contains(listing.tagValue))
        #expect(try await ListEvent(opening: event, with: owner) == list)
    }

    @Test func aListOtherClientsWroteLosesNoTagWhenWrittenAgain() async throws {
        let tags = [
            Event.Tag("p", [bob.publicKey.hexEncodedString(), "wss://relay.example.com", "Bob"]),
            Event.Tag("t", ["bicycles"]),
            Event.Tag("emoji", ["bike", "https://example.com/bike.png"]),
            .address(other)
        ]
        let theirs = try makeEvent("", kind: .bookmarks, tags: tags)

        var list = try await ListEvent(opening: theirs, with: owner)
        list.privateItems.append(.address(listing))
        let written = try await signed(list)

        #expect(written.tags == tags)
        #expect(try await ListEvent(opening: written, with: owner).privateItems == [.address(listing)])
    }

    // MARK: Sets

    @Test func aSetIsToldApartByItsIdentifierInItsDTag() async throws {
        let set = ListEvent(kind: 30003, identifier: "to-read", publicItems: [.address(listing)])

        let event = try await signed(set)

        #expect(event.tags.map(\.fields) == [["d", "to-read"], ["a", listing.tagValue]])
        #expect(event.address == Event.Address(kind: 30003, author: alice.publicKey, identifier: "to-read"))
        #expect(try await ListEvent(opening: event, with: owner) == set)
    }

    @Test func aListWithoutADTagHasNoIdentifier() async throws {
        let list = ListEvent(kind: .muteList, publicItems: [.word("spoiler")])

        let event = try await signed(list)

        #expect(event.tags(named: "d").isEmpty)
        #expect(try await ListEvent(opening: event, with: owner).identifier == nil)
    }

    // MARK: Private items

    @Test func privateItemsAreSealedToTheOwnerAndOpenOnlyForThem() async throws {
        let list = ListEvent(kind: .bookmarks, privateItems: [.address(listing), .address(other)])

        let event = try await signed(list)

        #expect(event.kind.rawValue == 10003)
        #expect(event.author == alice.publicKey)
        #expect(event.tags.isEmpty)
        #expect(!event.content.contains(listing.tagValue))
        #expect(!event.content.contains("bike"))
        let opened = try await ListEvent(opening: event, with: owner)
        #expect(opened == list)
        #expect(opened.privateItems.map(\.tag.fields) == [["a", listing.tagValue], ["a", other.tagValue]])
    }

    @Test func aListWithNoPrivateItemsHasNoContent() async throws {
        let list = ListEvent(kind: .bookmarks, publicItems: [.address(listing)])

        let event = try await signed(list)

        #expect(event.content.isEmpty)
        #expect(try await ListEvent(opening: event, with: owner) == list)
    }

    @Test func anotherKeysListIsRefused() async throws {
        let list = ListEvent(kind: .bookmarks, privateItems: [.address(listing)])
        let theirs = try await list.unsigned(sealedBy: stranger, createdAt: fixedNow).signed(by: stranger)
        await #expect(throws: SignerError.malformed(.authorMismatch)) {
            try await ListEvent(opening: theirs, with: owner)
        }

        // Even one whose private part another key sealed for this one isn't this key's list.
        let sealedForAlice = try ConversationKey(privateKey: bob, publicKey: alice.publicKey)
            .seal(#"[["a","\#(listing.tagValue)"]]"#)
        let planted = try makeEvent(sealedForAlice, by: bob, kind: .bookmarks)
        await #expect(throws: SignerError.malformed(.authorMismatch)) {
            try await ListEvent(opening: planted, with: owner)
        }
    }

    @Test func anotherKeyCantOpenThePrivatePart() async throws {
        let event = try await signed(ListEvent(kind: .muteList, privateItems: [.person(bob.publicKey)]))

        await #expect(throws: SignerError.malformed(.authenticationFailed)) {
            try await stranger.open(event.content, from: alice.publicKey)
        }
    }

    @Test func aListWhoseSealedPartWasChangedIsRefused() async throws {
        let sealed = try await ListEvent(kind: .bookmarks, privateItems: [.address(listing)])
            .unsigned(sealedBy: owner, createdAt: fixedNow).content
        var bytes = try #require(Data(base64Encoded: sealed))
        bytes[bytes.count / 2] ^= 0x01
        let tampered = try makeEvent(bytes.base64EncodedString(), kind: .bookmarks)

        await #expect(throws: SignerError.malformed(.authenticationFailed)) {
            try await ListEvent(opening: tampered, with: owner)
        }
    }

    @Test func fiveHundredPeopleFitInThePrivatePart() async throws {
        let people = (0..<500).map { _ in ListEvent.Item.person(PrivateKey().publicKey) }

        let event = try await signed(ListEvent(kind: .muteList, privateItems: people))

        #expect(try await ListEvent(opening: event, with: owner).privateItems == people)
    }

    // MARK: Private items another client sealed with NIP-04

    /// Private items as a client that seals with NIP-04 writes them: base64 text, then its IV.
    static let sealedWithNIP04 = "c2VhbGVkIGVsc2V3aGVyZQ==?iv=MDEyMzQ1Njc4OWFiY2RlZg=="

    @Test func privateItemsSealedWithNIP04AreKeptUnopened() async throws {
        let theirs = try makeEvent(Self.sealedWithNIP04, kind: .muteList, tags: [.publicKey(bob.publicKey)])

        let list = try await ListEvent(opening: theirs, with: owner)

        #expect(list.publicItems == [.person(bob.publicKey)])
        #expect(list.privateItems.isEmpty)
        #expect(list.unreadablePrivateContent == Self.sealedWithNIP04)
    }

    @Test func aListHoldingNIP04ItemsIsWrittenOnlyWhenTheyreDiscarded() async throws {
        let theirs = try makeEvent(Self.sealedWithNIP04, kind: .muteList, tags: [.publicKey(bob.publicKey)])
        var list = try await ListEvent(opening: theirs, with: owner)
        list.publicItems.append(.word("spoiler"))

        await #expect(throws: SignerError.malformed(.unreadableListContent)) {
            try await list.unsigned(sealedBy: owner, createdAt: fixedNow)
        }

        let person = PrivateKey().publicKey
        list.privateItems = [.person(person)]
        let written = try await list.unsigned(sealedBy: owner, createdAt: fixedNow, discardingUnreadable: true)
            .signed(by: owner)
        #expect(!written.content.contains("?iv="))
        let reopened = try await ListEvent(opening: written, with: owner)
        #expect(reopened.publicItems == [.person(bob.publicKey), .word("spoiler")])
        #expect(reopened.privateItems == [.person(person)])
        #expect(reopened.unreadablePrivateContent == nil)
    }

    @Test func aSealedPartThatIsntTagsIsRefused() async throws {
        let toSelf = try ConversationKey(privateKey: alice, publicKey: alice.publicKey)
        for text in [#"{"a":"b"}"#, "[[]]", #"[["a",1]]"#, "not JSON"] {
            let event = try makeEvent(try toSelf.seal(text), kind: .bookmarks)
            await #expect(throws: SignerError.malformed(.malformedEvent), "\(text)") {
                try await ListEvent(opening: event, with: owner)
            }
        }
    }

    // MARK: Reading a list without opening it

    @Test func aListReadsUnopenedWhenTheSignerWontOpenIt() async throws {
        let list = ListEvent(
            kind: 30000,
            identifier: "neighbours",
            publicItems: [.person(bob.publicKey), .word("spoiler")],
            privateItems: [.address(listing)]
        )
        let event = try await signed(list)
        let refusing = FakeSigner(alice, fallback: .refusal)
        await #expect(throws: SignerError.refused) {
            try await ListEvent(opening: event, with: refusing)
        }

        let unopened = ListEvent(unopened: event)

        #expect(unopened.kind == 30000)
        #expect(unopened.identifier == "neighbours")
        #expect(unopened.publicItems == [.person(bob.publicKey), .word("spoiler")])
        #expect(unopened.privateItems.isEmpty)
        #expect(unopened.unreadablePrivateContent == event.content)
    }

    @Test func aListReadUnopenedIsWrittenOnlyWhenItsSealedPartIsDiscarded() async throws {
        let event = try await signed(
            ListEvent(kind: .muteList, publicItems: [.word("spoiler")], privateItems: [.person(bob.publicKey)])
        )
        var list = ListEvent(unopened: event)
        list.publicItems.append(.topic("bicycles"))

        await #expect(throws: SignerError.malformed(.unreadableListContent)) {
            try await list.unsigned(sealedBy: owner, createdAt: fixedNow)
        }
    }

    @Test func aListWithNoSealedPartReadsWholeUnopenedWhoeverWroteIt() async throws {
        let list = ListEvent(kind: .bookmarks, publicItems: [.address(listing), .topic("bicycles")])
        let theirs = try await list.unsigned(sealedBy: stranger, createdAt: fixedNow).signed(by: stranger)

        #expect(ListEvent(unopened: theirs) == list)
    }
}
