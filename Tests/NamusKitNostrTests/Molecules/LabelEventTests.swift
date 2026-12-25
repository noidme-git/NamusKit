import Foundation
import NamusKitNostr
import Testing

/// Label events (NIP-32, kind 1985): their labels in the namespaces they declare, the things they label, and the
/// label events that can't be read.
struct LabelEventTests {
    let listing = Event.Address(kind: .classifiedListing, author: bob.publicKey, identifier: "bike")!
    let note: Event.ID

    init() throws {
        note = try makeEvent("bob's words", by: bob).id
    }

    /// A label event signed by `alice`, with `tags` and no content.
    func labelEvent(_ tags: [Event.Tag]) throws -> Event {
        try UnsignedEvent(author: alice.publicKey, kind: .label, tags: tags, createdAt: fixedNow).signed(with: alice)
    }

    @Test func aLabelEventIsOfTheTablesLabelKind() {
        let labels = LabelEvent(labels: [.init(namespace: "moderation", value: "held")], targets: [.event(note)])
        let unsigned = labels.unsigned(author: alice.publicKey, createdAt: fixedNow)

        #expect(unsigned.kind == .label)
        #expect(unsigned.kind.rawValue == 1985)
        #expect(unsigned.author == alice.publicKey)
        #expect(unsigned.createdAt == fixedNow)
    }

    @Test func eachNamespaceIsDeclaredOnceBeforeTheLabelsThenTheTargetsAndTheCallersTags() throws {
        let expiry = Event.Tag.expiration(fixedNow.addingTimeInterval(3_600))
        let labels = LabelEvent(
            labels: [
                .init(namespace: "moderation", value: "removed"),
                .init(namespace: "example.topics", value: "bikes"),
                .init(namespace: "moderation", value: "warning")
            ],
            targets: [.address(listing), .person(bob.publicKey)],
            comment: "Checked",
            tags: [expiry]
        )
        let unsigned = labels.unsigned(author: alice.publicKey, createdAt: fixedNow)

        #expect(unsigned.tags.map(\.fields) == [
            ["L", "moderation"],
            ["L", "example.topics"],
            ["l", "removed", "moderation"],
            ["l", "bikes", "example.topics"],
            ["l", "warning", "moderation"],
            ["a", "30402:\(bob.publicKey.hexEncodedString()):bike"],
            ["p", bob.publicKey.hexEncodedString()],
            ["expiration", "1700003600"]
        ])
        #expect(unsigned.content == "Checked")
        #expect(try LabelEvent(parsing: unsigned.signed(with: alice)) == labels)
    }

    @Test(arguments: [
        LabelEvent.Target.event(UnsignedEvent(author: bob.publicKey, kind: .textNote, createdAt: fixedNow).id),
        .person(bob.publicKey),
        .address(Event.Address(kind: .classifiedListing, author: bob.publicKey, identifier: "bike")!),
        .relay(URL(string: "wss://relay.example.com")!),
        .topic("bikes")
    ])
    func eachKindOfTargetRoundTrips(target: LabelEvent.Target) throws {
        let labels = LabelEvent(labels: [.init(namespace: "moderation", value: "held")], targets: [target])
        let event = try labels.unsigned(author: alice.publicKey, createdAt: fixedNow).signed(with: alice)

        #expect(try LabelEvent(parsing: event) == labels)
    }

    @Test func eachKindOfTargetIsInItsOwnTag() {
        let relay = URL(string: "wss://relay.example.com")!
        let labels = LabelEvent(
            labels: [.init(namespace: "moderation", value: "held")],
            targets: [.event(note), .person(bob.publicKey), .address(listing), .relay(relay), .topic("bikes")]
        )

        #expect(labels.unsigned(author: alice.publicKey, createdAt: fixedNow).tags.dropFirst(2).map(\.fields) == [
            ["e", note.hexEncodedString()],
            ["p", bob.publicKey.hexEncodedString()],
            ["a", listing.tagValue],
            ["r", "wss://relay.example.com"],
            ["t", "bikes"]
        ])
    }

    @Test func withNoNamespaceDeclaredALabelWithNoMarkIsUserContent() throws {
        let labels = try LabelEvent(parsing: labelEvent([Event.Tag("l", ["bikes"]), .event(note)]))

        #expect(labels.labels == [.init(namespace: "ugc", value: "bikes")])
    }

    @Test func withNoNamespaceDeclaredALabelKeepsItsMark() throws {
        let labels = try LabelEvent(parsing: labelEvent([Event.Tag("l", ["bikes", "example.topics"]), .event(note)]))

        #expect(labels.labels == [.init(namespace: "example.topics", value: "bikes")])
    }

    @Test func aLabelWhoseMarkNamesNoDeclaredNamespaceIsDropped() throws {
        let labels = try LabelEvent(parsing: labelEvent([
            Event.Tag("L", ["moderation"]),
            Event.Tag("l", ["removed", "moderation"]),
            Event.Tag("l", ["removed", "elsewhere"]),
            Event.Tag("l", ["held"]),
            Event.Tag("l", []),
            .event(note)
        ]))

        #expect(labels.labels == [.init(namespace: "moderation", value: "removed")])
        #expect(labels.tags.isEmpty)
    }

    @Test func aLabelEventWithNoTargetIsRefused() throws {
        let event = try labelEvent([Event.Tag("L", ["moderation"]), Event.Tag("l", ["removed", "moderation"])])

        #expect(throws: NostrError.malformedEvent) { try LabelEvent(parsing: event) }
    }

    @Test func aTargetTagThatNamesNothingIsKeptAmongTheTagsAndIsntATarget() throws {
        let unreadable = Event.Tag("e", ["not an ID"])
        let labels = try LabelEvent(parsing: labelEvent([
            Event.Tag("l", ["bikes", "example.topics"]), unreadable, .publicKey(bob.publicKey)
        ]))

        #expect(labels.targets == [.person(bob.publicKey)])
        #expect(labels.tags == [unreadable])
    }

    /// A relative word, a web page's address, words with spaces, and a relay's scheme with no host.
    @Test(arguments: ["bikes", "https://relay.example.com", "not a relay", "wss://"])
    func anRTagThatHoldsNoRelaysURLIsKeptAmongTheTagsAndIsntATarget(value: String) throws {
        let notARelay = Event.Tag("r", [value])
        let labels = try LabelEvent(parsing: labelEvent([
            Event.Tag("l", ["held", "moderation"]), notARelay, .publicKey(bob.publicKey)
        ]))

        #expect(labels.targets == [.person(bob.publicKey)])
        #expect(labels.tags == [notARelay])
    }

    @Test func aLabelEventWhoseOnlyRTagHoldsNoRelaysURLIsRefused() throws {
        let event = try labelEvent([Event.Tag("l", ["held"]), Event.Tag("r", ["bikes"])])

        #expect(throws: NostrError.malformedEvent) { try LabelEvent(parsing: event) }
    }

    @Test func anRTagThatHoldsARelaysURLWithAPortAndAPathIsATarget() throws {
        let relay = URL(string: "ws://relay.example.org:7777/inbox")!
        let relayTag = Event.Tag("r", [relay.absoluteString])
        let labels = try LabelEvent(parsing: labelEvent([Event.Tag("l", ["held"]), relayTag]))

        #expect(labels.targets == [.relay(relay)])
        #expect(labels.tags.isEmpty)
    }

    @Test func anEventOfAnotherKindIsntALabelEvent() throws {
        let note = try makeEvent(tags: [.publicKey(bob.publicKey)])

        #expect(throws: NostrError.unexpectedKind(.textNote)) { try LabelEvent(parsing: note) }
    }
}
