import Foundation
@testable import NamusKitNostr
import Testing

/// Events checked against IDs and signatures computed independently, with the BIP-340 reference implementation and
/// Python's `json.dumps`, which escapes as JavaScript's `JSON.stringify` does.
struct EventTests {
    /// NIP-19's sample private key, whose public key is 7e7e9c42….
    static let sampleKey = "67dea2ed018072d675f5415ecfaed7d2597555e202d85b3d65ea4e58d2d92ffa"
    static let samplePublicKey = "7e7e9c42a91bfef19fa929e5fda1b72e0ebc1a4c1141673e2794234d86addf4e"

    /// The text every special character of NIP-01's escaping rules is in, with a control character, a slash and
    /// characters beyond ASCII.
    static let awkwardContent = "quote \" backslash \\ newline \n tab \t cr \r bs \u{8} ff \u{c} ctrl \u{1} slash / "
        + "unicode é 😀"

    @Test func theIDIsTheSHA256OfTheSerialization() throws {
        let key = try PrivateKey(hexEncoded: Self.sampleKey)
        let event = UnsignedEvent(author: key.publicKey, kind: .textNote, content: "hello", createdAt: fixedNow)

        #expect(String(bytes: event.serialization, encoding: .utf8)
            == #"[0,"7e7e9c42a91bfef19fa929e5fda1b72e0ebc1a4c1141673e2794234d86addf4e",1700000000,1,[],"hello"]"#)
        #expect(event.id.hexEncodedString() == "eeaf6019d3539958822e623fa80fea5459003a6d9bfbf79014b01fd9bb11d46b")
    }

    @Test func theSerializationEscapesAsJSONStringifyDoes() throws {
        let key = try PrivateKey(hexEncoded: Self.sampleKey)
        let event = UnsignedEvent(
            author: key.publicKey,
            kind: .textNote,
            tags: [
                .publicKey(key.publicKey),
                Event.Tag("e", [String(repeating: "a", count: 64), "wss://relay.example.com/"])
            ],
            content: Self.awkwardContent,
            createdAt: fixedNow
        )

        let expected = #"[0,"7e7e9c42a91bfef19fa929e5fda1b72e0ebc1a4c1141673e2794234d86addf4e",1700000000,1,"#
            + #"[["p","7e7e9c42a91bfef19fa929e5fda1b72e0ebc1a4c1141673e2794234d86addf4e"],"#
            + #"["e","aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","wss://relay.example.com/"]],"#
            + #""quote \" backslash \\ newline \n tab \t cr \r bs \b ff \f ctrl \u0001 slash / unicode é 😀"]"#
        #expect(String(bytes: event.serialization, encoding: .utf8) == expected)
        #expect(event.id.hexEncodedString() == "cdf1863e54ea76a31574ff6c55e3b157e2981d6249f567bb846a17988d403d4f")
    }

    @Test func signingWithFixedRandomnessGivesTheReferenceSignature() throws {
        let key = try PrivateKey(hexEncoded: Self.sampleKey)
        let unsigned = UnsignedEvent(author: key.publicKey, kind: .textNote, content: "hello", createdAt: fixedNow)
        let signature = key.signature(
            for: unsigned.id.rawRepresentation,
            auxiliaryRandomness: [UInt8](repeating: 0, count: 32)
        )

        #expect(signature.hexEncodedString() == "40045d0127d727726c2be839764058c35f1824bc71b2dafff5fdfc9f897c1430"
            + "4f92e08d0c6be1db907483e2356f17110e786d693b70fa5fbf819460dea0b398")
        let event = try Event(unsigned, signature: signature)
        #expect(event.id == unsigned.id)
        #expect(event.author == key.publicKey)
    }

    @Test func readsAnEventFromItsJSON() throws {
        let json = #"{"content":"hello","created_at":1700000000,"#
            + #""id":"eeaf6019d3539958822e623fa80fea5459003a6d9bfbf79014b01fd9bb11d46b","kind":1,"#
            + #""pubkey":"7e7e9c42a91bfef19fa929e5fda1b72e0ebc1a4c1141673e2794234d86addf4e","#
            + #""sig":"40045d0127d727726c2be839764058c35f1824bc71b2dafff5fdfc9f897c1430"#
            + #"4f92e08d0c6be1db907483e2356f17110e786d693b70fa5fbf819460dea0b398","tags":[],"extra":true}"#

        let event = try Event(parsing: Data(json.utf8))

        #expect(event.content == "hello")
        #expect(event.kind == .textNote)
        #expect(event.createdAt == fixedNow)
        #expect(event.author.hexEncodedString() == Self.samplePublicKey)
        #expect(event.tags.isEmpty)
    }

    @Test func anEventChangedAfterSigningIsRefused() throws {
        let event = try makeEvent("hello")
        let changed = event.jsonText.replacingOccurrences(of: #""hello""#, with: #""hellO""#)

        #expect(throws: NostrError.invalidEventID) {
            try Event(parsing: Data(changed.utf8))
        }
    }

    @Test func anEventSignedByAnotherKeyIsRefused() throws {
        let event = try makeEvent("hello")
        let forged = try Event.ID(hexEncoded: event.id.hexEncodedString())
        let signature = bob.signature(for: forged.rawRepresentation)
        let json = event.jsonText.replacingOccurrences(
            of: event.signature.hexEncodedString(),
            with: signature.hexEncodedString()
        )

        #expect(throws: NostrError.invalidSignature) {
            try Event(parsing: Data(json.utf8))
        }
        #expect(throws: NostrError.invalidSignature) {
            try Event(event.unsignedEvent, signature: signature)
        }
    }

    @Test(arguments: [
        #"[]"#,
        #"{"content":"","created_at":1700000000,"kind":1,"tags":[]}"#,
        #"{"content":"","created_at":1.5,"id":"","kind":1,"pubkey":"","sig":"","tags":[]}"#,
        #"{"content":"","created_at":-1,"id":"","kind":1,"pubkey":"","sig":"","tags":[]}"#,
        #"{"content":"","created_at":1,"id":"","kind":70000,"pubkey":"","sig":"","tags":[]}"#,
        #"{"content":"","created_at":1,"id":"","kind":"1","pubkey":"","sig":"","tags":[]}"#,
        #"{"content":"","created_at":1,"id":"","kind":1,"pubkey":"","sig":"","tags":[[]]}"#,
        #"{"content":"","created_at":1,"id":"","kind":1,"pubkey":"","sig":"","tags":[["p",1]]}"#,
        #"{"content":"","created_at":1,"id":"","kind":1,"pubkey":"","sig":"","tags":{}}"#,
        #"{"content":1,"created_at":1,"id":"","kind":1,"pubkey":"","sig":"","tags":[]}"#,
        #"{"content":"","content":"","created_at":1,"id":"","kind":1,"pubkey":"","sig":"","tags":[]}"#
    ])
    func refusesJSONThatIsntAnEvent(json: String) {
        #expect(throws: NostrError.malformedEvent) {
            try Event(parsing: Data(json.utf8))
        }
    }

    @Test func anEventRoundTripsThroughCodable() throws {
        let event = try makeEvent(Self.awkwardContent, tags: [.publicKey(bob.publicKey), .expiration(fixedNow)])
        let data = try JSONEncoder().encode(event)
        #expect(try JSONDecoder().decode(Event.self, from: data) == event)
        #expect(try Event(parsing: data) == event)
    }

    @Test func signingWithAKeyThatIsntTheAuthorsIsRefused() {
        let unsigned = UnsignedEvent(author: alice.publicKey, kind: .textNote, createdAt: fixedNow)
        #expect(throws: NostrError.authorMismatch) {
            try unsigned.signed(with: bob)
        }
    }

    @Test func datesHaveWholeSeconds() {
        var unsigned = UnsignedEvent(
            author: alice.publicKey,
            kind: .textNote,
            createdAt: fixedNow.addingTimeInterval(0.9)
        )
        #expect(unsigned.createdAt == fixedNow)
        unsigned.createdAt = Date(timeIntervalSince1970: -5)
        #expect(unsigned.createdAt == Date(timeIntervalSince1970: 0))
    }

    @Test func kindsSayHowRelaysKeepTheirEvents() {
        #expect(Event.Kind.metadata.isReplaceable)
        #expect(Event.Kind.followList.isReplaceable)
        #expect(Event.Kind.relayList.isReplaceable)
        #expect(!Event.Kind.textNote.isReplaceable)
        #expect(Event.Kind.clientAuthentication.isEphemeral)
        #expect(Event.Kind(rawValue: 30023).isAddressable)
        #expect(!Event.Kind.giftWrap.isEphemeral)
        #expect(Event.Kind.giftWrap.rawValue == 1059)
    }

    @Test func tagsHaveANameAndValues() throws {
        let hint = URL(string: "wss://relay.example.com")!
        let id = try makeEvent().id

        #expect(Event.Tag.publicKey(bob.publicKey, relay: hint).fields
            == ["p", bob.publicKey.hexEncodedString(), "wss://relay.example.com"])
        #expect(Event.Tag.event(id).fields == ["e", id.hexEncodedString()])
        #expect(Event.Tag.expiration(fixedNow.addingTimeInterval(0.5)).fields == ["expiration", "1700000000"])
        // Dates out of range, or not finite, are kept within the range event dates have, never a crash.
        #expect(Event.Tag.expiration(Date(timeIntervalSince1970: -5)).value == "0")
        #expect(Event.Tag.expiration(Date(timeIntervalSince1970: .infinity)).value == "9007199254740991")
        #expect(Event.Tag.expiration(Date(timeIntervalSince1970: .nan)).value == "0")
        #expect(Event.Tag("d").value == nil)
        #expect(throws: NostrError.malformedEvent) {
            try Event.Tag(fields: [])
        }

        let event = try makeEvent(tags: [
            .publicKey(bob.publicKey),
            Event.Tag("t", ["swift"]),
            .publicKey(alice.publicKey)
        ])
        #expect(event.tags(named: "p").compactMap(\.value)
            == [bob.publicKey.hexEncodedString(), alice.publicKey.hexEncodedString()])
    }

    @Test func aDirectMessageNamesItsRecipientsAndWhatItAnswers() throws {
        let reply = try makeEvent().id
        let message = UnsignedEvent.directMessage(
            "hi",
            from: alice.publicKey,
            to: [bob.publicKey],
            replyingTo: reply,
            createdAt: fixedNow
        )

        #expect(message.kind == .directMessage)
        #expect(message.tags == [.publicKey(bob.publicKey), .event(reply)])
        #expect(message.content == "hi")
    }

    @Test func anUnsignedEventCarriesItsIDAndChecksItWhenRead() throws {
        let rumor = UnsignedEvent(author: alice.publicKey, kind: .directMessage, content: "hi", createdAt: fixedNow)
        #expect(try UnsignedEvent(parsing: Data(rumor.jsonText.utf8)) == rumor)
        #expect(rumor.jsonText.contains(rumor.id.hexEncodedString()))

        let withoutID = rumor.jsonText.replacingOccurrences(of: #""id":"\#(rumor.id.hexEncodedString())","#, with: "")
        #expect(try UnsignedEvent(parsing: Data(withoutID.utf8)) == rumor)

        let wrongID = rumor.jsonText.replacingOccurrences(
            of: rumor.id.hexEncodedString(),
            with: String(repeating: "0", count: 64)
        )
        #expect(throws: NostrError.invalidEventID) {
            try UnsignedEvent(parsing: Data(wrongID.utf8))
        }
    }

    @Test func anEventIDReadsBackFromHex() throws {
        let id = try makeEvent().id
        #expect(try Event.ID(hexEncoded: id.hexEncodedString()) == id)
        #expect(throws: NostrError.invalidEventID) {
            try Event.ID(hexEncoded: "abcd")
        }
    }
}
