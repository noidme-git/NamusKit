import Foundation
@testable import NamusKitNostr
import NamusKitTesting
import NamusKitWire
import Testing

/// This kit's output for the conformance check (see `Conformance`): each test builds one fixture, reads it back with
/// this kit, and writes it for nostr-tools while Tools/nostr-conformance/run.sh runs.
@Suite(.timeLimit(.minutes(1)))
struct ConformanceOutputTests {
    @Test func signedEvents() throws {
        var entries: [EventsFixture.Entry] = []
        for sample in try Conformance.eventSamples {
            let event = try sample.event.signed(with: Conformance.key(sample.signer))
            let json = event.jsonText
            #expect(try Event(parsing: Data(json.utf8)) == event, "\(sample.name)")
            entries.append(EventsFixture.Entry(
                name: sample.name,
                signer: sample.signer,
                json: json,
                note: event.id.note,
                replaceable: event.kind.isReplaceable,
                ephemeral: event.kind.isEphemeral,
                addressable: event.kind.isAddressable
            ))
        }
        let rumor = try Self.directMessage()
        #expect(try UnsignedEvent(parsing: Data(rumor.jsonText.utf8)) == rumor)

        try Conformance.write(
            EventsFixture(
                implementation: Conformance.implementation,
                keys: Conformance.keys,
                events: entries,
                rumors: [EventsFixture.Rumor(name: "direct message", author: "alice", json: rumor.jsonText)]
            ),
            as: "events.json"
        )
    }

    @Test func nip44Payloads() throws {
        let pairs = Conformance.agreements
        let agreements = try pairs.map { privateKey, publicKey in
            let key = try Conformance.conversationKey(privateKey, with: publicKey)
            return NIP44Fixture.Agreement(
                privateKey: privateKey,
                publicKey: publicKey,
                conversationKey: Hex.encode(key.rawRepresentation)
            )
        }

        var payloads: [NIP44Fixture.Payload] = []
        for (index, plaintext) in Conformance.plaintexts.enumerated() {
            let (sender, recipient) = pairs[index % pairs.count]
            var generator = SeededRandomNumberGenerator(seed: UInt64(index + 1))
            let nonce = generator.nextBytes(count: 32)
            let payload = try Conformance.conversationKey(sender, with: recipient).seal(plaintext.text, nonce: nonce)
            let opened = try Conformance.conversationKey(recipient, with: sender).open(payload)
            #expect(Array(opened.utf8) == Array(plaintext.text.utf8), "\(plaintext.name)")
            payloads.append(NIP44Fixture.Payload(
                name: plaintext.name,
                sender: sender,
                recipient: recipient,
                plaintext: plaintext.text,
                nonce: Hex.encode(nonce),
                payload: payload
            ))
        }

        try Conformance.write(
            NIP44Fixture(
                implementation: Conformance.implementation,
                keys: Conformance.keys,
                conversationKeys: agreements,
                payloads: payloads
            ),
            as: "nip44.json"
        )
    }

    @Test func giftWraps() async throws {
        let wrapping = GiftWrapping(limits: Conformance.sealingLimits)
        let sender = try LocalSigner(Conformance.key("alice"), limits: Conformance.sealingLimits)
        var wraps: [GiftWrapsFixture.Wrap] = []
        for wrapCase in try Self.wrapCases() {
            let recipient = try Conformance.key(wrapCase.recipient)
            let wrap = try await wrapping.wrap(
                wrapCase.rumor,
                for: recipient.publicKey,
                sealedBy: sender,
                tags: wrapCase.tags,
                at: fixedNow
            )
            let unwrapped = try await wrapping.unwrap(wrap, with: LocalSigner(recipient))
            #expect(unwrapped == wrapCase.rumor, "\(wrapCase.name)")
            wraps.append(GiftWrapsFixture.Wrap(
                name: wrapCase.name,
                sender: "alice",
                recipient: wrapCase.recipient,
                wrap: wrap.jsonText,
                rumor: wrapCase.rumor.jsonText
            ))
        }

        try Conformance.write(
            GiftWrapsFixture(
                implementation: Conformance.implementation,
                keys: Conformance.keys,
                now: Conformance.now,
                dateSpread: Int(wrapping.dateSpread.components.seconds),
                wraps: wraps
            ),
            as: "gift-wraps.json"
        )
    }

    @Test func filters() throws {
        let events = try Self.filteredEvents()
        var entries: [FiltersFixture.Entry] = []
        for (name, filter) in try Self.filters(for: events) {
            let json = JSONValue.canonicalText(filter.json)
            #expect(try Filter(json: JSONValue(parsing: Data(json.utf8))) == filter, "\(name)")
            entries.append(FiltersFixture.Entry(
                name: name,
                json: json,
                matches: events.filter { filter.matches($0.event) }.map(\.name)
            ))
        }

        try Conformance.write(
            FiltersFixture(
                implementation: Conformance.implementation,
                keys: Conformance.keys,
                events: events.map { FiltersFixture.NamedEvent(name: $0.name, json: $0.event.jsonText) },
                filters: entries
            ),
            as: "filters.json"
        )
    }

    @Test func relayMessages() throws {
        let alice = try Conformance.key("alice")
        let bob = try Conformance.key("bob")
        let event = try Self.signed("For you", by: bob, tags: [.publicKey(alice.publicKey)])
        let accepted = try Self.signed("Kept", by: alice)
        let refused = try Self.signed("Refused", by: alice)
        let refusal = RelayReason("blocked: not on the list")
        let closing = RelayReason("error: shutting down")
        let notice = "Maintenance at noon"
        let id = Conformance.subscriptionID
        let messages = RelayMessagesFixture.Messages(
            event: RelayMessage.event(subscriptionID: id, event).encoded(),
            endOfStoredEvents: RelayMessage.endOfStoredEvents(subscriptionID: id).encoded(),
            accepted: RelayMessage.eventResult(eventID: accepted.id, isAccepted: true, reason: RelayReason(""))
                .encoded(),
            refused: RelayMessage.eventResult(eventID: refused.id, isAccepted: false, reason: refusal).encoded(),
            closed: RelayMessage.closed(subscriptionID: id, reason: closing).encoded(),
            notice: RelayMessage.notice(notice).encoded(),
            challenge: RelayMessage.challenge(Conformance.challenge).encoded()
        )
        for text in messages.all {
            #expect(try RelayMessage(parsing: text).encoded() == text)
        }
        let filters = [
            Filter(kinds: [.textNote], tags: ["p": [alice.publicKey.hexEncodedString()]]),
            Filter(authors: [bob.publicKey])
        ]

        try Conformance.write(
            RelayMessagesFixture(
                implementation: Conformance.implementation,
                keys: Conformance.keys,
                subscriptionID: id,
                filters: filters.map { JSONValue.canonicalText($0.json) },
                event: event.jsonText,
                accepted: accepted.jsonText,
                refused: refused.jsonText,
                refusal: refusal.message,
                closing: closing.message,
                notice: notice,
                challenge: Conformance.challenge,
                messages: messages
            ),
            as: "relay-messages.json"
        )
    }
}

extension ConformanceOutputTests {
    @Test func countMessages() throws {
        let alice = try Conformance.key("alice")
        let bob = try Conformance.key("bob")
        let id = Conformance.subscriptionID
        let filters = [
            Filter(authors: [alice.publicKey], kinds: [.textNote], search: "bicycle"),
            Filter(kinds: [.reaction], tags: ["p": [bob.publicKey.hexEncodedString()]], since: fixedNow)
        ]
        let request = ClientMessage.count(subscriptionID: id, filters: filters).encoded()
        #expect(try ClientMessage(parsing: request) == .count(subscriptionID: id, filters: filters))
        let results = [
            ("exact", CountResult(count: 42)),
            ("estimated", CountResult(count: 93_412_452, isApproximate: true)),
            ("none", CountResult(count: 0))
        ]
        let answers = results.map { name, result in
            CountMessagesFixture.Answer(
                name: name,
                text: RelayMessage.count(subscriptionID: id, result).encoded(),
                count: result.count,
                approximate: result.isApproximate
            )
        }
        for (answer, (_, result)) in zip(answers, results) {
            #expect(try RelayMessage(parsing: answer.text) == .count(subscriptionID: id, result))
        }

        try Conformance.write(
            CountMessagesFixture(
                implementation: Conformance.implementation,
                keys: Conformance.keys,
                subscriptionID: id,
                filters: filters.map { JSONValue.canonicalText($0.json) },
                request: request,
                answers: answers
            ),
            as: "count-messages.json"
        )
    }
}

// MARK: - Parts

extension ConformanceOutputTests {
    /// One gift wrap to make: the rumor it holds, who it's for, and the wrap's own tags.
    struct WrapCase {
        let name: String
        let rumor: UnsignedEvent
        let recipient: String
        var tags: [Event.Tag] = []
    }

    /// An event `key` signs, at the fixtures' date unless given.
    static func signed(
        _ content: String,
        by key: PrivateKey,
        kind: Event.Kind = .textNote,
        tags: [Event.Tag] = [],
        at date: Date = fixedNow
    ) throws -> Event {
        try UnsignedEvent(author: key.publicKey, kind: kind, tags: tags, content: content, createdAt: date)
            .signed(with: key)
    }

    /// A private message from alice to bob (NIP-17), the rumor the gift wraps hold.
    static func directMessage(
        _ text: String = "See you at eight",
        replyingTo reply: Event.ID? = nil
    ) throws -> UnsignedEvent {
        try .directMessage(
            text,
            from: Conformance.key("alice").publicKey,
            to: [Conformance.key("bob").publicKey],
            replyingTo: reply,
            createdAt: fixedNow
        )
    }

    /// The gift wraps alice sends: to bob, a copy to herself, a reply in a wrap that expires, a long message, and one
    /// whose seal is longer than NIP-44's two-byte length carries.
    static func wrapCases() throws -> [WrapCase] {
        let message = try directMessage()
        let repliedTo = try Event.ID(hexEncoded: String(repeating: "cd", count: 32))
        let expiry = Event.Tag.expiration(fixedNow.addingTimeInterval(86_400))
        return [
            WrapCase(name: "direct message", rumor: message, recipient: "bob"),
            WrapCase(name: "copy for the sender", rumor: message, recipient: "alice"),
            WrapCase(
                name: "reply in a wrap that expires",
                rumor: try directMessage("Eight is fine", replyingTo: repliedTo),
                recipient: "bob",
                tags: [expiry]
            ),
            WrapCase(
                name: "long message",
                rumor: try directMessage(String(repeating: SampleText.joinedEmoji + " ", count: 700)),
                recipient: "bob"
            ),
            WrapCase(
                name: "seal longer than the two-byte length carries",
                rumor: try directMessage(SampleText.words(10_000)),
                recipient: "bob"
            )
        ]
    }

    /// The events the filters are tried on.
    static func filteredEvents() throws -> [(name: String, event: Event)] {
        let alice = try Conformance.key("alice")
        let bob = try Conformance.key("bob")
        let note = try signed("A note", by: alice, tags: [Event.Tag("t", ["nostr"]), .publicKey(bob.publicKey)])
        let reaction = try signed(
            "+",
            by: bob,
            kind: .reaction,
            tags: [.event(note.id), .publicKey(alice.publicKey)],
            at: fixedNow.addingTimeInterval(60)
        )
        let metadata = try signed(
            #"{"name":"alice"}"#,
            by: alice,
            kind: .metadata,
            at: fixedNow.addingTimeInterval(-3_600)
        )
        let article = try signed(
            "Words",
            by: bob,
            kind: 30_023,
            tags: [Event.Tag("d", ["an-article"])],
            at: fixedNow.addingTimeInterval(3_600)
        )
        return [("note", note), ("reaction", reaction), ("metadata", metadata), ("article", article)]
    }

    /// Filters of every condition, alone and together, with the edges of each.
    static func filters(for events: [(name: String, event: Event)]) throws -> [(String, Filter)] {
        let alice = try Conformance.key("alice").publicKey
        let bob = try Conformance.key("bob").publicKey
        let note = try #require(events.first { $0.name == "note" }).event
        let minuteBefore = fixedNow.addingTimeInterval(-60)
        let minuteAfter = fixedNow.addingTimeInterval(60)
        return [
            ("everything", Filter()),
            ("by alice", Filter(authors: [alice])),
            ("by nobody", Filter(authors: [])),
            ("notes and reactions", Filter(kinds: [.textNote, .reaction])),
            ("of no kind", Filter(kinds: [])),
            ("by ID", Filter(ids: [note.id])),
            ("tagging alice", Filter(tags: ["p": [alice.hexEncodedString()]])),
            ("reactions to the note", Filter(kinds: [.reaction], tags: ["e": [note.id.hexEncodedString()]])),
            ("tagging bob about nostr", Filter(tags: ["p": [bob.hexEncodedString()], "t": ["nostr"]])),
            ("tagging nothing", Filter(tags: ["p": []])),
            ("an article by its d tag", Filter(tags: ["d": ["an-article"]])),
            ("since now", Filter(since: fixedNow)),
            ("until now", Filter(until: fixedNow)),
            ("within a minute", Filter(since: minuteBefore, until: minuteAfter)),
            ("bob's, limited to one", Filter(authors: [bob], limit: 1)),
            ("by bob about nostr", Filter(authors: [bob], tags: ["t": ["nostr"]]))
        ]
    }
}
