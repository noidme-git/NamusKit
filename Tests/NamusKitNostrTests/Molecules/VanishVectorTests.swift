import Foundation
import NamusKitNostr
import NamusKitTesting
import Testing

/// The relay vectors' `vanish` area: the requests to vanish (NIP-62) the kit makes and the one it refuses to make, so a
/// relay can check which it acts on. Each sample holds the tags NIP-62 gives its request, worked out by hand, or none
/// when the kit refuses it; the area's file holds the unsigned event the kit makes, with its ID.
///
/// A relay's tests play the relay at `wss://relay.example.com`: it acts on a request that names it or every relay, and
/// on no other. A refused request's line holds only what was asked, a request that names no relay or names a web
/// page's address rather than a relay's, which a relay ignores.
struct VanishVectorTests {
    /// The key that asks to be forgotten: a test key, which protects nothing.
    static let author = PrivateKey(testSeed: "vanish-author").publicKey
    /// 1 January 2026, 00:00:00 UTC.
    static let newYear = 1_767_225_600
    /// The relay a relay's tests play, and another.
    static let thisRelay = "wss://relay.example.com"
    static let otherRelay = "wss://other.example.org"

    /// One request: the relays it names, or nil for every relay, and the tags NIP-62 gives it, worked out by hand.
    struct Sample: Sendable, CustomTestStringConvertible {
        let name: String
        let relays: [String]?
        let reason: String
        /// The request's tags; nil when the kit refuses to make it.
        let tags: [[String]]?

        var testDescription: String { name }

        init(_ name: String, relays: [String]?, reason: String = "", tags: [[String]]?) {
            self.name = name
            self.relays = relays
            self.reason = reason
            self.tags = tags
        }
    }

    static let samples = [
        Sample("this-relay", relays: [thisRelay], tags: [["relay", thisRelay]]),
        Sample(
            "this-relay-and-another-with-a-reason",
            relays: [thisRelay, otherRelay],
            reason: "leaving",
            tags: [["relay", thisRelay], ["relay", otherRelay]]
        ),
        Sample("another-relay-only", relays: [otherRelay], tags: [["relay", otherRelay]]),
        Sample(
            "each-relay-named-once",
            relays: [otherRelay, thisRelay, otherRelay],
            tags: [["relay", otherRelay], ["relay", thisRelay]]
        ),
        Sample("everywhere", relays: nil, tags: [["relay", "ALL_RELAYS"]]),
        Sample("refused-names-no-relay", relays: [], tags: nil),
        Sample("refused-names-a-web-address", relays: ["https://relay.example.com"], tags: nil)
    ]

    /// A case's input: who asks to be forgotten, and by which relays.
    struct Input: Encodable, Sendable {
        /// The author's public key, in hex.
        let author: String
        let createdAt: Int
        /// True for a request to every relay, whose `relays` is empty.
        let everywhere: Bool
        let reason: String
        let relays: [String]

        init(_ sample: Sample) {
            author = VanishVectorTests.author.hexEncodedString()
            createdAt = VanishVectorTests.newYear
            everywhere = sample.relays == nil
            reason = sample.reason
            relays = sample.relays ?? []
        }
    }

    /// What the kit makes of it: the request, or a refusal.
    struct Expect: Encodable, Sendable {
        /// The request, unsigned, with its ID.
        var event: UnsignedEvent?
        /// True when the kit refuses to make the request.
        var refused: Bool?
    }

    /// The request the kit makes for `sample`.
    static func request(for sample: Sample) throws -> UnsignedEvent {
        let scope: VanishScope = try sample.relays.map { relays in
            VanishScope.relays(try relays.map { try #require(URL(string: $0)) })
        } ?? .everywhere
        return try UnsignedEvent.requestToVanish(
            from: scope,
            by: author,
            reason: sample.reason,
            createdAt: Date(timeIntervalSince1970: TimeInterval(newYear))
        )
    }

    @Test(arguments: samples)
    func eachSampleIsMadeOrRefusedAsNIP62Says(_ sample: Sample) throws {
        guard let tags = sample.tags else {
            #expect(throws: NostrError.invalidRequestToVanish) { try Self.request(for: sample) }
            return
        }
        let request = try Self.request(for: sample)
        #expect(request.kind == .requestToVanish)
        #expect(request.content == sample.reason)
        #expect(request.tags.map(\.fields) == tags)
    }

    @Test func theVanishAreaIsWhatTheKitMakes() throws {
        let cases = try Self.samples.map { sample in
            var expect = Expect()
            if sample.tags == nil {
                expect.refused = true
            } else {
                expect.event = try Self.request(for: sample)
            }
            return RelayVectors.Case(sample.name, input: Input(sample), expect: expect)
        }
        try RelayVectors.check(area: "vanish", cases)
    }
}
