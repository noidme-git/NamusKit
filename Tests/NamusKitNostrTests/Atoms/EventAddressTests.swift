import Foundation
import NamusKitNostr
import Testing

/// Addresses of replaceable and addressable events (NIP-01), and the `a`, `d` and `k` tags that carry them, checked
/// against the forms NIP-01 and NIP-09 write out.
struct EventAddressTests {
    /// NIP-19's sample public key.
    static let author = "7e7e9c42a91bfef19fa929e5fda1b72e0ebc1a4c1141673e2794234d86addf4e"

    @Test func anAddressReadsAndWritesItsTagValue() throws {
        let text = "30402:\(Self.author):bike-2026"
        let address = try #require(EventAddress(tagValue: text))

        #expect(address.kind == 30402)
        #expect(address.author.hexEncodedString() == Self.author)
        #expect(address.identifier == "bike-2026")
        #expect(address.tagValue == text)
    }

    @Test func anIdentifierMayHoldColonsAndBeEmpty() throws {
        let withColons = try #require(EventAddress(tagValue: "30402:\(Self.author):a:b:c"))
        #expect(withColons.identifier == "a:b:c")

        let replaceable = try #require(EventAddress(tagValue: "10003:\(Self.author):"))
        #expect(replaceable.identifier.isEmpty)
        #expect(replaceable.tagValue == "10003:\(Self.author):")
    }

    @Test(arguments: [
        "",
        "30402",
        "30402:\(author)",
        "+30402:\(author):d",
        "65536:\(author):d",
        "1:\(author):d",
        "30402:\(author.uppercased()):d",
        "30402:\(String(author.dropLast())):d",
        "30402:zz\(String(author.dropFirst(2))):d",
        "10003:\(author):not-empty"
    ])
    func malformedOrImpossibleAddressesAreRefused(_ text: String) {
        #expect(EventAddress(tagValue: text) == nil)
    }

    @Test func onlyReplaceableAndAddressableKindsHaveAddresses() {
        #expect(EventAddress(kind: .textNote, author: alice.publicKey, identifier: "") == nil)
        #expect(EventAddress(kind: 20000, author: alice.publicKey, identifier: "") == nil)
        #expect(EventAddress(kind: .relayList, author: alice.publicKey, identifier: "x") == nil)
        #expect(EventAddress(kind: .relayList, author: alice.publicKey, identifier: "")?.tagValue
            == "10002:\(alice.publicKey.hexEncodedString()):")
        #expect(EventAddress(kind: 30402, author: alice.publicKey, identifier: "")?.identifier == "")
    }

    @Test func anAddressableEventsAddressComesFromItsKindAuthorAndDTag() throws {
        let key = PrivateKey()
        let event = UnsignedEvent(
            author: key.publicKey,
            kind: 30402,
            tags: [.identifier("bike"), .identifier("ignored")],
            createdAt: fixedNow
        )

        #expect(event.address == EventAddress(kind: 30402, author: key.publicKey, identifier: "bike"))
        #expect(try event.signed(with: key).address == event.address)
    }

    @Test func anAddressableEventWithoutADTagHasTheEmptyIdentifier() {
        let event = UnsignedEvent(author: alice.publicKey, kind: 30402, createdAt: fixedNow)
        #expect(event.address?.identifier == "")
    }

    @Test func aReplaceableEventsAddressHasTheEmptyIdentifierWhateverItsTags() {
        let event = UnsignedEvent(
            author: alice.publicKey, kind: .relayList, tags: [.identifier("x")], createdAt: fixedNow
        )
        #expect(event.address == EventAddress(kind: .relayList, author: alice.publicKey, identifier: ""))
    }

    @Test func aRegularEventHasNoAddress() {
        #expect(UnsignedEvent(author: alice.publicKey, kind: .textNote, createdAt: fixedNow).address == nil)
    }

    @Test func theTagsAreWrittenAsNIP01AndNIP09SpellThem() throws {
        let address = try #require(EventAddress(tagValue: "30402:\(Self.author):bike"))
        let relay = URL(string: "wss://relay.example.com")!

        #expect(Event.Tag.address(address).fields == ["a", "30402:\(Self.author):bike"])
        let fields = Event.Tag.address(address, relay: relay).fields
        #expect(fields == ["a", "30402:\(Self.author):bike", "wss://relay.example.com"])
        #expect(Event.Tag.identifier("bike").fields == ["d", "bike"])
        #expect(Event.Tag.kind(30402).fields == ["k", "30402"])
    }

    @Test func anAddressIsCodedAsItsTagValue() throws {
        let address = try #require(EventAddress(tagValue: "30402:\(Self.author):bike"))
        let data = try JSONEncoder().encode(address)

        #expect(String(bytes: data, encoding: .utf8) == "\"30402:\(Self.author):bike\"")
        #expect(try JSONDecoder().decode(EventAddress.self, from: data) == address)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(EventAddress.self, from: Data("\"1:\(Self.author):bike\"".utf8))
        }
    }
}
