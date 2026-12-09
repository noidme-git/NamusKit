import Foundation
@testable import NamusKitNostr
import NamusKitWire
import Testing

/// nostr-tools' output, checked by this kit (see `Conformance`). Runs only once nostr-tools' checker has written its
/// fixtures, as Tools/nostr-conformance/run.sh has it do; skipped in a plain `swift test`.
@Suite(.enabled(if: Conformance.inputDirectory != nil, "Tools/nostr-conformance/run.sh runs these"))
struct ConformanceInputTests {
    @Test func signedEvents() throws {
        let fixture = try Conformance.read(EventsFixture.self, from: "events.json")
        try Self.expectOurKeys(fixture.keys)
        let samples = try Dictionary(uniqueKeysWithValues: Conformance.eventSamples.map { ($0.name, $0) })
        #expect(Set(fixture.events.map(\.name)) == Set(samples.keys))

        for entry in fixture.events {
            let event = try Event(parsing: Data(entry.json.utf8))
            let sample = try #require(samples[entry.name])
            let signer = try Conformance.key(entry.signer)
            #expect(event.author == signer.publicKey, "\(entry.name)")
            #expect(event.kind == sample.event.kind, "\(entry.name)")
            #expect(event.tags == sample.event.tags, "\(entry.name)")
            #expect(Array(event.content.utf8) == Array(sample.event.content.utf8), "\(entry.name)")
            #expect(event.createdAt == sample.event.createdAt, "\(entry.name)")
            #expect(try Event.ID(note: entry.note) == event.id, "\(entry.name)")
            #expect(event.id.note == entry.note, "\(entry.name)")
            #expect(event.kind.isReplaceable == entry.replaceable, "\(entry.name)")
            #expect(event.kind.isEphemeral == entry.ephemeral, "\(entry.name)")
            #expect(event.kind.isAddressable == entry.addressable, "\(entry.name)")
            // Written again by this kit, it's the same JSON value, whatever the order of its keys.
            let written = try JSONValue(parsing: Data(event.jsonText.utf8))
            #expect(try written == JSONValue(parsing: Data(entry.json.utf8)), "\(entry.name)")
        }
        for rumor in fixture.rumors {
            let event = try UnsignedEvent(parsing: Data(rumor.json.utf8))
            let author = try Conformance.key(rumor.author)
            #expect(event.author == author.publicKey, "\(rumor.name)")
        }
    }

    @Test func nip44Payloads() throws {
        let fixture = try Conformance.read(NIP44Fixture.self, from: "nip44.json")
        try Self.expectOurKeys(fixture.keys)
        #expect(fixture.conversationKeys.isEmpty == false)
        for agreement in fixture.conversationKeys {
            let key = try ConversationKey(
                privateKey: Conformance.key(agreement.privateKey),
                publicKey: Conformance.key(agreement.publicKey).publicKey
            )
            #expect(Hex.encode(key.rawRepresentation) == agreement.conversationKey)
        }

        let plaintexts = Dictionary(uniqueKeysWithValues: Conformance.plaintexts.map { ($0.name, $0.text) })
        #expect(Set(fixture.payloads.map(\.name)) == Set(plaintexts.keys))
        for payload in fixture.payloads {
            let opened = try ConversationKey(
                privateKey: Conformance.key(payload.recipient),
                publicKey: Conformance.key(payload.sender).publicKey
            ).open(payload.payload)
            #expect(Array(opened.utf8) == Array(payload.plaintext.utf8), "\(payload.name)")
            #expect(Array(opened.utf8) == plaintexts[payload.name].map { Array($0.utf8) }, "\(payload.name)")

            let sealed = try ConversationKey(
                privateKey: Conformance.key(payload.sender),
                publicKey: Conformance.key(payload.recipient).publicKey
            ).seal(payload.plaintext, nonce: Hex.decode(payload.nonce))
            #expect(sealed == payload.payload, "\(payload.name)")
        }
    }

    @Test func giftWraps() throws {
        let fixture = try Conformance.read(GiftWrapsFixture.self, from: "gift-wraps.json")
        try Self.expectOurKeys(fixture.keys)
        #expect(fixture.wraps.isEmpty == false)
        let wrapping = GiftWrapping()
        let earliest = Date(timeIntervalSince1970: TimeInterval(fixture.now - fixture.dateSpread))
        let latest = Date(timeIntervalSince1970: TimeInterval(fixture.now))

        for entry in fixture.wraps {
            let recipient = try Conformance.key(entry.recipient)
            let sender = try Conformance.key(entry.sender)
            let wrap = try Event(parsing: Data(entry.wrap.utf8))
            let expected = try UnsignedEvent(parsing: Data(entry.rumor.utf8))

            let rumor = try wrapping.unwrap(wrap, with: recipient)
            #expect(rumor == expected, "\(entry.name)")
            #expect(Array(rumor.content.utf8) == Array(expected.content.utf8), "\(entry.name)")
            #expect(rumor.author == sender.publicKey, "\(entry.name)")
            #expect(wrap.tags.first == .publicKey(recipient.publicKey), "\(entry.name)")

            let sealJSON = try ConversationKey(privateKey: recipient, publicKey: wrap.author).open(wrap.content)
            let seal = try Event(parsing: Data(sealJSON.utf8))
            #expect(seal.author == sender.publicKey, "\(entry.name)")
            for date in [wrap.createdAt, seal.createdAt] {
                #expect((earliest...latest).contains(date), "\(entry.name)")
            }
        }
    }

    @Test func filters() throws {
        let fixture = try Conformance.read(FiltersFixture.self, from: "filters.json")
        try Self.expectOurKeys(fixture.keys)
        let events = try fixture.events.map { ($0.name, try Event(parsing: Data($0.json.utf8))) }
        #expect(fixture.filters.isEmpty == false)
        for entry in fixture.filters {
            let filter = try Filter(json: JSONValue(parsing: Data(entry.json.utf8)))
            let matches = events.filter { filter.matches($0.1) }.map(\.0)
            #expect(matches == entry.matches, "\(entry.name)")
        }
    }

    @Test func clientMessages() throws {
        let fixture = try Conformance.read(ClientMessagesFixture.self, from: "client-messages.json")
        try Self.expectOurKeys(fixture.keys)
        let filters = try fixture.filters.map { try Filter(json: JSONValue(parsing: Data($0.utf8))) }

        #expect(
            try ClientMessage(parsing: fixture.request)
                == .request(subscriptionID: fixture.subscriptionID, filters: filters)
        )
        #expect(try ClientMessage(parsing: fixture.close) == .close(subscriptionID: fixture.subscriptionID))
        let published = try Event(parsing: Data(fixture.published.utf8))
        #expect(try ClientMessage(parsing: fixture.publish) == .event(published))

        #expect(fixture.authentications.isEmpty == false)
        let now = Date(timeIntervalSince1970: TimeInterval(fixture.now))
        for authentication in fixture.authentications {
            guard case .challengeResponse(let response) = try ClientMessage(parsing: authentication.text) else {
                Issue.record("Not a challenge response: \(authentication.text)")
                continue
            }
            let signer = try Conformance.key(authentication.signer)
            #expect(response.author == signer.publicKey)
            #expect(response.kind == .challengeResponse)
            #expect(response.tags == [Event.Tag("relay", [fixture.relay]), Event.Tag("challenge", [fixture.challenge])])
            #expect(response.content.isEmpty)
            #expect(abs(response.createdAt.timeIntervalSince(now)) <= 600)
        }
    }

    /// Checks that nostr-tools derived the same public keys and NIP-19 forms from the seed keys' secrets.
    static func expectOurKeys(
        _ keys: [String: KeyFixture],
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        #expect(keys.isEmpty == false, sourceLocation: sourceLocation)
        for (name, key) in keys {
            let ours = try KeyFixture(Conformance.key(name))
            #expect(key == ours, "\(name)", sourceLocation: sourceLocation)
        }
    }
}
