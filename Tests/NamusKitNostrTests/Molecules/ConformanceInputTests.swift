import Foundation
@testable import NamusKitNostr
import NamusKitWire
import Testing

/// nostr-tools' output, checked by this kit (see `Conformance`). Runs only once nostr-tools' checker has written its
/// fixtures, as Tools/nostr-conformance/run.sh has it do; skipped in a plain `swift test`.
///
/// Each fixture must hold every case this kit's output tests wrote, by name, and each entry is checked on its own: one
/// this kit refuses is recorded under its name, and the entries after it are still checked.
@Suite(.enabled(if: Conformance.inputDirectory != nil, "Tools/nostr-conformance/run.sh runs these"))
struct ConformanceInputTests {
    @Test func signedEvents() throws {
        let fixture = try Conformance.read(EventsFixture.self, from: "events.json")
        Self.expectOurKeys(fixture.keys)
        let samples = try Dictionary(uniqueKeysWithValues: Conformance.eventSamples.map { ($0.name, $0) })
        #expect(Set(fixture.events.map(\.name)) == Set(samples.keys))
        #expect(fixture.rumors.map(\.name) == ["direct message"])

        for entry in fixture.events {
            let name = Comment(rawValue: entry.name)
            Self.check(entry.name) {
                let event = try Event(parsing: Data(entry.json.utf8))
                let sample = try #require(samples[entry.name], name)
                let signer = try Conformance.key(entry.signer)
                #expect(event.author == signer.publicKey, name)
                #expect(event.kind == sample.event.kind, name)
                #expect(event.tags == sample.event.tags, name)
                #expect(Array(event.content.utf8) == Array(sample.event.content.utf8), name)
                #expect(event.createdAt == sample.event.createdAt, name)
                #expect(try Event.ID(note: entry.note) == event.id, name)
                #expect(event.id.note == entry.note, name)
                #expect(event.kind.isReplaceable == entry.replaceable, name)
                #expect(event.kind.isEphemeral == entry.ephemeral, name)
                #expect(event.kind.isAddressable == entry.addressable, name)
                // Written again by this kit, it's the same JSON value, whatever the order of its keys.
                let written = try JSONValue(parsing: Data(event.jsonText.utf8))
                #expect(try written == JSONValue(parsing: Data(entry.json.utf8)), name)
            }
        }
        for rumor in fixture.rumors {
            Self.check(rumor.name) {
                let event = try UnsignedEvent(parsing: Data(rumor.json.utf8))
                let author = try Conformance.key(rumor.author)
                #expect(event.author == author.publicKey, Comment(rawValue: rumor.name))
            }
        }
    }

    @Test func nip44Payloads() throws {
        let fixture = try Conformance.read(NIP44Fixture.self, from: "nip44.json")
        Self.expectOurKeys(fixture.keys)
        let agreed = fixture.conversationKeys.map { "\($0.privateKey) with \($0.publicKey)" }
        #expect(Set(agreed) == Set(Conformance.agreements.map { "\($0.0) with \($0.1)" }))
        for (agreement, pair) in zip(fixture.conversationKeys, agreed) {
            Self.check(pair) {
                let key = try Conformance.conversationKey(agreement.privateKey, with: agreement.publicKey)
                #expect(Hex.encode(key.rawRepresentation) == agreement.conversationKey, Comment(rawValue: pair))
            }
        }

        let plaintexts = Dictionary(uniqueKeysWithValues: Conformance.plaintexts.map { ($0.name, $0.text) })
        #expect(Set(fixture.payloads.map(\.name)) == Set(plaintexts.keys))
        for payload in fixture.payloads {
            let name = Comment(rawValue: payload.name)
            Self.check(payload.name) {
                // Opened under the default limits, as an app that doesn't change them opens it.
                let opened = try ConversationKey(
                    privateKey: Conformance.key(payload.recipient),
                    publicKey: Conformance.key(payload.sender).publicKey
                ).open(payload.payload)
                #expect(Array(opened.utf8) == Array(payload.plaintext.utf8), name)
                #expect(Array(opened.utf8) == plaintexts[payload.name].map { Array($0.utf8) }, name)

                let sealing = try Conformance.conversationKey(payload.sender, with: payload.recipient)
                #expect(try sealing.seal(payload.plaintext, nonce: Hex.decode(payload.nonce)) == payload.payload, name)
            }
        }
    }

    /// nostr-tools seals text of 65,536 bytes and more with NIP-44's six-byte length. This kit opens it under its
    /// default limits, and refuses it under a limit the two-byte length carries.
    @Test func sixByteLengthPayloads() throws {
        let fixture = try Conformance.read(NIP44Fixture.self, from: "nip44.json")
        let longestTwoByte = ConversationKey.Limits.longestShortLength
        let long = fixture.payloads.filter { $0.plaintext.utf8.count > longestTwoByte }
        #expect(long.isEmpty == false)
        for payload in long {
            let name = Comment(rawValue: payload.name)
            Self.check(payload.name) {
                let recipient = try Conformance.key(payload.recipient)
                let sender = try Conformance.key(payload.sender).publicKey
                let opened = try ConversationKey(privateKey: recipient, publicKey: sender).open(payload.payload)
                #expect(Array(opened.utf8) == Array(payload.plaintext.utf8), name)

                let twoByteOnly = ConversationKey.Limits(maximumOpenedLength: longestTwoByte)
                let strict = try ConversationKey(privateKey: recipient, publicKey: sender, limits: twoByteOnly)
                #expect(throws: NostrError.invalidPlaintextLength, name) { try strict.open(payload.payload) }
            }
        }
    }

    @Test func giftWraps() throws {
        let fixture = try Conformance.read(GiftWrapsFixture.self, from: "gift-wraps.json")
        Self.expectOurKeys(fixture.keys)
        let cases = try ConformanceOutputTests.wrapCases().map(\.name) + ["nip17 direct message"]
        #expect(Set(fixture.wraps.map(\.name)) == Set(cases))
        // The default limits, as an app that doesn't change them unwraps.
        let wrapping = GiftWrapping()
        let earliest = Date(timeIntervalSince1970: TimeInterval(fixture.now - fixture.dateSpread))
        let latest = Date(timeIntervalSince1970: TimeInterval(fixture.now))

        for entry in fixture.wraps {
            let name = Comment(rawValue: entry.name)
            Self.check(entry.name) {
                let recipient = try Conformance.key(entry.recipient)
                let sender = try Conformance.key(entry.sender)
                let wrap = try Event(parsing: Data(entry.wrap.utf8))
                let expected = try UnsignedEvent(parsing: Data(entry.rumor.utf8))

                let rumor = try wrapping.unwrap(wrap, with: recipient)
                #expect(rumor == expected, name)
                #expect(Array(rumor.content.utf8) == Array(expected.content.utf8), name)
                #expect(rumor.author == sender.publicKey, name)
                #expect(wrap.tags.first == .publicKey(recipient.publicKey), name)

                let sealJSON = try ConversationKey(privateKey: recipient, publicKey: wrap.author).open(wrap.content)
                let seal = try Event(parsing: Data(sealJSON.utf8))
                #expect(seal.author == sender.publicKey, name)
                for date in [wrap.createdAt, seal.createdAt] {
                    #expect((earliest...latest).contains(date), name)
                }
            }
        }
    }

    @Test func filters() throws {
        let fixture = try Conformance.read(FiltersFixture.self, from: "filters.json")
        Self.expectOurKeys(fixture.keys)
        let ours = try ConformanceOutputTests.filteredEvents()
        #expect(fixture.events.map(\.name) == ours.map(\.name))
        let filterNames = try ConformanceOutputTests.filters(for: ours).map(\.0)
        #expect(Set(fixture.filters.map(\.name)) == Set(filterNames))

        var events: [(name: String, event: Event)] = []
        for entry in fixture.events {
            Self.check(entry.name) {
                events.append((entry.name, try Event(parsing: Data(entry.json.utf8))))
            }
        }
        for entry in fixture.filters {
            Self.check(entry.name) {
                let filter = try Filter(json: JSONValue(parsing: Data(entry.json.utf8)))
                let matches = events.filter { filter.matches($0.event) }.map(\.name)
                #expect(matches == entry.matches, Comment(rawValue: entry.name))
            }
        }
    }

    @Test func clientMessages() throws {
        let fixture = try Conformance.read(ClientMessagesFixture.self, from: "client-messages.json")
        Self.expectOurKeys(fixture.keys)
        let filters = try fixture.filters.map { try Filter(json: JSONValue(parsing: Data($0.utf8))) }

        #expect(
            try ClientMessage(parsing: fixture.request)
                == .request(subscriptionID: fixture.subscriptionID, filters: filters)
        )
        #expect(try ClientMessage(parsing: fixture.close) == .close(subscriptionID: fixture.subscriptionID))
        let published = try Event(parsing: Data(fixture.published.utf8))
        #expect(try ClientMessage(parsing: fixture.publish) == .event(published))

        #expect(fixture.authentications.map(\.signer).sorted() == Conformance.people.keys.sorted())
        let now = Date(timeIntervalSince1970: TimeInterval(fixture.now))
        for authentication in fixture.authentications {
            let label = "AUTH by \(authentication.signer)"
            let name = Comment(rawValue: label)
            Self.check(label) {
                guard case .challengeResponse(let response) = try ClientMessage(parsing: authentication.text) else {
                    Issue.record("\(label): not a challenge response")
                    return
                }
                let signer = try Conformance.key(authentication.signer)
                #expect(response.author == signer.publicKey, name)
                #expect(response.kind == .challengeResponse, name)
                let tags = [Event.Tag("relay", [fixture.relay]), Event.Tag("challenge", [fixture.challenge])]
                #expect(response.tags == tags, name)
                #expect(response.content.isEmpty, name)
                #expect(abs(response.createdAt.timeIntervalSince(now)) <= 600, name)
            }
        }
    }

    @Test func countMessages() throws {
        let fixture = try Conformance.read(CountMessagesFixture.self, from: "count-messages.json")
        Self.expectOurKeys(fixture.keys)
        let filters = try fixture.filters.map { try Filter(json: JSONValue(parsing: Data($0.utf8))) }

        #expect(
            try ClientMessage(parsing: fixture.request)
                == .count(subscriptionID: fixture.subscriptionID, filters: filters)
        )
    }

    /// Checks that nostr-tools derived the same keys from the seed keys' secrets: the same public key, in hex, and
    /// NIP-19 forms this kit reads back as the same keys.
    static func expectOurKeys(_ keys: [String: KeyFixture], sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(keys.keys.sorted() == Conformance.people.keys.sorted(), sourceLocation: sourceLocation)
        for (person, key) in keys {
            let name = Comment(rawValue: person)
            check(person, sourceLocation: sourceLocation) {
                let ours = try Conformance.key(person)
                let publicKeys = [try PublicKey(hexEncoded: key.publicKey), try PublicKey(npub: key.npub)]
                let secret = try PrivateKey(nsec: key.nsec)
                #expect(key == KeyFixture(ours), name, sourceLocation: sourceLocation)
                #expect(publicKeys == [ours.publicKey, ours.publicKey], name, sourceLocation: sourceLocation)
                #expect(secret.rawRepresentation == ours.rawRepresentation, name, sourceLocation: sourceLocation)
            }
        }
    }

    /// Runs the checks of one entry of a fixture, and records an error they throw under the entry's `name`, so an
    /// entry this kit refuses is named and the entries after it are still checked.
    static func check(_ name: String, sourceLocation: SourceLocation = #_sourceLocation, _ body: () throws -> Void) {
        do {
            try body()
        } catch is ExpectationFailedError {
            // A `#require` that failed has recorded its issue, with the entry's name, as it threw.
        } catch {
            Issue.record("\(name): \(error)", sourceLocation: sourceLocation)
        }
    }
}
