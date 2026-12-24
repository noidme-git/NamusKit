import Foundation
@testable import NamusKitNostr
import NamusKitWire
import Testing

/// Other implementations' output, checked by this kit (see `Conformance`): nostr-tools' and the relay module's. The
/// tests of each implementation's fixtures run only once it has written them, as Tools/nostr-conformance/run.sh has it
/// do, and are skipped in a plain `swift test`; the tests here, of how this kit reads them, run in every one.
///
/// Each entry is checked on its own, by ``FixtureCheck``: one this kit refuses is named in the problems a check
/// returns, and the entries after it are still checked.
@Suite(.timeLimit(.minutes(1)))
struct ConformanceInputTests {
    /// The relay module's files name each person by the seed their key comes from, and give their public key, with its
    /// npub in the NIP-44 and gift-wrap files, but no secret key or nsec; its events have no NIP-19 note, and no
    /// rumors. The shapes this kit writes read them.
    @Test func theRelayModulesFilesReadAsTheShapesThisKitWrites() async throws {
        let alice = try Conformance.key("alice").publicKey
        let bob = try Conformance.key("bob").publicKey
        let publicKeys = """
            {"alice": {"publicKey": "\(alice.hexEncodedString())"}, "bob": {"publicKey": "\(bob.hexEncodedString())"}}
            """
        let withNPubs = """
            {"alice": {"publicKey": "\(alice.hexEncodedString())", "npub": "\(alice.npub)"},
             "bob": {"publicKey": "\(bob.hexEncodedString())", "npub": "\(bob.npub)"}}
            """
        let events = try JSONDecoder().decode(EventsFixture.self, from: Data("""
            {"implementation": "relay-go", "keys": \(publicKeys), "events": [{"name": "empty content",
             "signer": "alice", "json": "{}", "replaceable": false, "ephemeral": false, "addressable": false}]}
            """.utf8))
        let nip44 = try JSONDecoder().decode(NIP44Fixture.self, from: Data("""
            {"implementation": "relay-go", "keys": \(withNPubs), "conversationKeys": [], "payloads": []}
            """.utf8))
        let wraps = try JSONDecoder().decode(GiftWrapsFixture.self, from: Data("""
            {"implementation": "relay-go", "keys": \(withNPubs), "now": 1700000000, "dateSpread": 172800, "wraps": []}
            """.utf8))

        #expect(events.events.map(\.note) == [nil])
        #expect(events.rumors == nil)
        for keys in [events.keys, nip44.keys, wraps.keys] {
            #expect(keys.values.allSatisfy { $0.secretKey == nil && $0.nsec == nil })
            let refused = await FixtureCheck.keys(keys)
            #expect(refused == [])
        }
    }

    /// A key is checked in each form its fixture gives, and only those, against the key its person's seed gives.
    @Test func aKeyFormThatIsntTheSeedsIsRefusedNamingThePerson() async throws {
        let bob = try Conformance.key("bob").publicKey
        var keys = Conformance.keys
        keys["alice"]?.secretKey = nil
        keys["alice"]?.nsec = nil
        let withoutSecrets = await FixtureCheck.keys(keys)
        #expect(withoutSecrets == [])

        keys["alice"]?.npub = bob.npub
        keys.removeValue(forKey: "bob")
        let refused = await FixtureCheck.keys(keys)
        #expect(refused == ["bob: no key", "alice: its npub isn't the seed's key"])
    }

    @Test func anEventWithOneChangedByteIsRefusedNamingIt() async throws {
        let event = try ConformanceOutputTests.signed("Hello, Nostr", by: Conformance.key("alice"))
        let entry = EventsFixture.Entry(
            name: "a note",
            signer: "alice",
            json: event.jsonText,
            note: nil,
            replaceable: false,
            ephemeral: false,
            addressable: false
        )
        var changed = entry
        changed.name = "a changed note"
        changed.json = entry.json.replacing("Hello", with: "Jello")

        let refused = await FixtureCheck.events([entry, changed])
        #expect(refused == ["a changed note: invalidEventID"])
    }

    @Test func aPayloadWithOneChangedByteIsRefusedNamingIt() async throws {
        let nonce = Data(repeating: 7, count: 32)
        let sealed = try Conformance.conversationKey("alice", with: "bob").seal("Hello, Bob", nonce: nonce)
        let payload = NIP44Fixture.Payload(
            name: "a greeting",
            sender: "alice",
            recipient: "bob",
            plaintext: "Hello, Bob",
            nonce: Hex.encode(nonce),
            payload: sealed
        )
        var changed = payload
        changed.name = "a changed greeting"
        changed.payload = Self.changingOneLetter(of: sealed, at: 60)

        let refused = await FixtureCheck.payloads([payload, changed])
        #expect(refused == ["a changed greeting: authenticationFailed"])
    }

    @Test func aGiftWrapWithOneChangedByteIsRefusedNamingIt() async throws {
        let rumor = try ConformanceOutputTests.directMessage()
        let wrapping = GiftWrapping()
        let alice = try LocalSigner(Conformance.key("alice"))
        let wrap = try await wrapping.wrap(rumor, for: Conformance.key("bob").publicKey, sealedBy: alice, at: fixedNow)
        let entry = GiftWrapsFixture.Wrap(
            name: "a message",
            sender: "alice",
            recipient: "bob",
            wrap: wrap.jsonText,
            rumor: rumor.jsonText
        )
        var changed = entry
        changed.name = "a changed message"
        let content = try #require(entry.wrap.range(of: #""content":""#))
        let offset = entry.wrap.utf8.distance(from: entry.wrap.startIndex, to: content.upperBound)
        changed.wrap = Self.changingOneLetter(of: entry.wrap, at: offset)
        let fixture = GiftWrapsFixture(
            implementation: "relay-go",
            keys: Conformance.keys,
            now: Conformance.now,
            dateSpread: Int(wrapping.dateSpread.components.seconds),
            wraps: [entry, changed]
        )

        let refused = await FixtureCheck.wraps(fixture)
        #expect(refused == ["a changed message: invalidEventID"])
    }

    /// `text` with its first ASCII letter at or after `offset`, counted in UTF-8 bytes, changed to another letter.
    static func changingOneLetter(of text: String, at offset: Int) -> String {
        let start = text.utf8.index(text.startIndex, offsetBy: offset)
        guard let index = text[start...].firstIndex(where: { $0.isASCII && $0.isLetter }) else { return text }
        var changed = text
        changed.replaceSubrange(index...index, with: text[index] == "a" ? "b" : "a")
        return changed
    }
}

extension ConformanceInputTests {
    /// nostr-tools' fixtures, made from the parts this kit's output tests wrote: each holds every case those wrote, by
    /// name, and every form of each key, worked out from the seeds' secrets.
    @Suite(.enabled(if: Conformance.Source.nostrTools.directory != nil, "Tools/nostr-conformance/run.sh runs these"))
    struct NostrTools {
        @Test func signedEvents() async throws {
            let fixture = try Conformance.read(EventsFixture.self, from: "events.json", of: .nostrTools)
            await Self.expectOurKeys(fixture.keys)
            let samples = try Dictionary(uniqueKeysWithValues: Conformance.eventSamples.map { ($0.name, $0.event) })
            #expect(Set(fixture.events.map(\.name)) == Set(samples.keys))
            #expect(fixture.events.filter { $0.note == nil }.map(\.name) == [])
            let problems = await FixtureCheck.problems(in: fixture.events, named: \.name) { entry in
                let event = try FixtureCheck.event(entry)
                guard let sample = samples[entry.name] else { throw Mismatch("this kit made no event of that name") }
                try Mismatch.unless(event.kind == sample.kind, "its kind isn't the sample's")
                try Mismatch.unless(event.tags == sample.tags, "its tags aren't the sample's")
                let sameContent = Array(event.content.utf8) == Array(sample.content.utf8)
                try Mismatch.unless(sameContent, "its content isn't the sample's")
                try Mismatch.unless(event.createdAt == sample.createdAt, "its date isn't the sample's")
            }
            #expect(problems == [])

            #expect(fixture.rumors?.map(\.name) == ["direct message"])
            let rumorProblems = await FixtureCheck.problems(in: fixture.rumors ?? [], named: \.name) { rumor in
                let event = try UnsignedEvent(parsing: Data(rumor.json.utf8))
                let author = try FixtureCheck.person(rumor.author).publicKey
                try Mismatch.unless(event.author == author, "it isn't \(rumor.author)'s")
            }
            #expect(rumorProblems == [])
        }

        @Test func nip44Payloads() async throws {
            let fixture = try Conformance.read(NIP44Fixture.self, from: "nip44.json", of: .nostrTools)
            await Self.expectOurKeys(fixture.keys)
            let refusedAgreements = await FixtureCheck.agreements(fixture.conversationKeys)
            #expect(refusedAgreements == [])
            let plaintexts = Dictionary(uniqueKeysWithValues: Conformance.plaintexts.map { ($0.name, $0.text) })
            #expect(Set(fixture.payloads.map(\.name)) == Set(plaintexts.keys))
            let otherTexts = fixture.payloads.filter { payload in
                plaintexts[payload.name].map { Array($0.utf8) } != Array(payload.plaintext.utf8)
            }
            #expect(otherTexts.map(\.name) == [])
            let refusedPayloads = await FixtureCheck.payloads(fixture.payloads)
            #expect(refusedPayloads == [])
        }

        /// nostr-tools seals text of 65,536 bytes and more with NIP-44's six-byte length. This kit opens it under its
        /// default limits, and refuses it under a limit the two-byte length carries.
        @Test func sixByteLengthPayloads() async throws {
            let fixture = try Conformance.read(NIP44Fixture.self, from: "nip44.json", of: .nostrTools)
            let refusedLongPayloads = await FixtureCheck.sixByteLengths(fixture.payloads)
            #expect(refusedLongPayloads == [])
        }

        @Test func giftWraps() async throws {
            let fixture = try Conformance.read(GiftWrapsFixture.self, from: "gift-wraps.json", of: .nostrTools)
            await Self.expectOurKeys(fixture.keys)
            let cases = try ConformanceOutputTests.wrapCases().map(\.name) + ["nip17 direct message"]
            #expect(Set(fixture.wraps.map(\.name)) == Set(cases))
            let refusedWraps = await FixtureCheck.wraps(fixture)
            #expect(refusedWraps == [])
        }

        @Test func filters() async throws {
            let fixture = try Conformance.read(FiltersFixture.self, from: "filters.json", of: .nostrTools)
            await Self.expectOurKeys(fixture.keys)
            let ours = try ConformanceOutputTests.filteredEvents()
            #expect(fixture.events.map(\.name) == ours.map(\.name))
            let filterNames = try ConformanceOutputTests.filters(for: ours).map(\.0)
            #expect(Set(fixture.filters.map(\.name)) == Set(filterNames))

            var events: [(name: String, event: Event)] = []
            let unread = await FixtureCheck.problems(in: fixture.events, named: \.name) { entry in
                events.append((entry.name, try Event(parsing: Data(entry.json.utf8))))
            }
            #expect(unread == [])
            let mismatched = await FixtureCheck.problems(in: fixture.filters, named: \.name) { entry in
                let filter = try Filter(json: JSONValue(parsing: Data(entry.json.utf8)))
                let matches = events.filter { filter.matches($0.event) }.map(\.name)
                try Mismatch.unless(matches == entry.matches, "it matches \(matches), not \(entry.matches)")
            }
            #expect(mismatched == [])
        }

        @Test func clientMessages() async throws {
            let fixture = try Conformance.read(
                ClientMessagesFixture.self,
                from: "client-messages.json",
                of: .nostrTools
            )
            await Self.expectOurKeys(fixture.keys)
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
            let tags = [Event.Tag("relay", [fixture.relay]), Event.Tag("challenge", [fixture.challenge])]
            let problems = await FixtureCheck.problems(in: fixture.authentications, named: \.signer) { login in
                guard case .challengeResponse(let response) = try ClientMessage(parsing: login.text) else {
                    throw Mismatch("it isn't a challenge response")
                }
                let signer = try FixtureCheck.person(login.signer).publicKey
                try Mismatch.unless(response.author == signer, "another key signed it")
                try Mismatch.unless(response.kind == .challengeResponse, "its kind isn't a challenge response's")
                try Mismatch.unless(response.tags == tags, "its tags aren't the relay's and the challenge's")
                try Mismatch.unless(response.content.isEmpty, "it has content")
                try Mismatch.unless(abs(response.createdAt.timeIntervalSince(now)) <= 600, "it's dated far from now")
            }
            #expect(problems == [])
        }

        @Test func countMessages() async throws {
            let fixture = try Conformance.read(CountMessagesFixture.self, from: "count-messages.json", of: .nostrTools)
            await Self.expectOurKeys(fixture.keys)
            let filters = try fixture.filters.map { try Filter(json: JSONValue(parsing: Data($0.utf8))) }

            #expect(
                try ClientMessage(parsing: fixture.request)
                    == .count(subscriptionID: fixture.subscriptionID, filters: filters)
            )
        }

        /// Checks that nostr-tools worked out every form of each person's key from the seeds' secrets, as this kit
        /// does, and that this kit reads each form as the seed's key.
        static func expectOurKeys(
            _ keys: [String: KeyFixture],
            sourceLocation: SourceLocation = #_sourceLocation
        ) async {
            #expect(keys == Conformance.keys, sourceLocation: sourceLocation)
            let refused = await FixtureCheck.keys(keys)
            #expect(refused == [], sourceLocation: sourceLocation)
        }
    }
}

extension ConformanceInputTests {
    /// The relay module's fixtures, made from parts of its own: each holds the cases the check is about, and gives its
    /// people's public keys, by their seeds, with no secret key.
    @Suite(.enabled(if: Conformance.Source.relayModule.directory != nil, "Tools/nostr-conformance/run.sh runs these"))
    struct RelayModule {
        @Test func signedEvents() async throws {
            let fixture = try Conformance.read(EventsFixture.self, from: "events.json", of: .relayModule)
            let refusedKeys = await FixtureCheck.keys(fixture.keys)
            #expect(refusedKeys == [])
            let refusedEvents = await FixtureCheck.events(fixture.events)
            #expect(refusedEvents == [])
            // Events of every kind class: regular, then replaceable, ephemeral and addressable.
            let classes = Set(fixture.events.map { [$0.replaceable, $0.ephemeral, $0.addressable] })
            let regular = [false, false, false]
            #expect(classes == [regular, [true, false, false], [false, true, false], [false, false, true]])
        }

        @Test func nip44Payloads() async throws {
            let fixture = try Conformance.read(NIP44Fixture.self, from: "nip44.json", of: .relayModule)
            let refusedKeys = await FixtureCheck.keys(fixture.keys)
            #expect(refusedKeys == [])
            let refusedAgreements = await FixtureCheck.agreements(fixture.conversationKeys)
            #expect(refusedAgreements == [])
            let refusedPayloads = await FixtureCheck.payloads(fixture.payloads)
            #expect(refusedPayloads == [])
            // Text of one byte, and of the longest two-byte length.
            let lengths = Set(fixture.payloads.map(\.plaintext.utf8.count))
            #expect(lengths.isSuperset(of: [1, ConversationKey.Limits.longestShortLength]))
        }

        /// The relay module seals text of 65,536 bytes and more with NIP-44's six-byte length, as nostr-tools does.
        @Test func sixByteLengthPayloads() async throws {
            let fixture = try Conformance.read(NIP44Fixture.self, from: "nip44.json", of: .relayModule)
            let refusedLongPayloads = await FixtureCheck.sixByteLengths(fixture.payloads)
            #expect(refusedLongPayloads == [])
        }

        @Test func giftWraps() async throws {
            let fixture = try Conformance.read(GiftWrapsFixture.self, from: "gift-wraps.json", of: .relayModule)
            let refusedKeys = await FixtureCheck.keys(fixture.keys)
            #expect(refusedKeys == [])
            let refusedWraps = await FixtureCheck.wraps(fixture)
            #expect(refusedWraps == [])
            // A wrap to another person, a copy for its sender, and a seal longer than the two-byte length carries.
            #expect(fixture.wraps.contains { $0.sender != $0.recipient })
            #expect(fixture.wraps.contains { $0.sender == $0.recipient })
            var seals: [String] = []
            for entry in fixture.wraps {
                if let seal = try? await FixtureCheck.seal(of: entry, in: fixture) { seals.append(seal) }
            }
            #expect(seals.contains { $0.utf8.count > ConversationKey.Limits.longestShortLength })
        }
    }
}
