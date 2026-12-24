import Foundation
import NamusKitNostr
import NamusKitTesting
import Testing

/// The relay vectors' `deletions` area: the deletion requests (NIP-09) the kit makes and those it refuses to make, so a
/// relay's write policy can check that it takes the first and refuses the second. Each sample holds the tags NIP-09
/// gives its request, worked out by hand, or none when the kit refuses it; the area's file holds the unsigned event the
/// kit makes, with its ID, and what the kit reads back from it once signed.
///
/// A refused request's line holds only what was asked: a relay makes the event a client that doesn't check would send,
/// with an `e` tag for each ID, an `a` tag for each address and a `k` tag for each kind, and refuses it.
struct DeletionVectorTests {
    /// The key whose events are deleted, which asks for it: a test key, which protects nothing.
    static let authorKey = PrivateKey(testSeed: "deletion-author")
    static let author = authorKey.publicKey.hexEncodedString()
    /// Another author's key.
    static let other = PrivateKey(testSeed: "deletion-other").publicKey.hexEncodedString()
    /// 1 January 2026, 00:00:00 UTC.
    static let newYear = 1_767_225_600
    /// Two events' IDs, made up.
    static let firstID = String(repeating: "ab", count: 32)
    static let secondID = String(repeating: "cd", count: 32)
    /// The author's listing, an addressable event, and their bookmarks, a replaceable one.
    static let listing = "30402:\(author):bike"
    static let bookmarks = "10003:\(author):"

    /// One request: what it names, and the tags NIP-09 gives it, worked out by hand.
    struct Sample: Sendable, CustomTestStringConvertible {
        let name: String
        let ids: [String]
        let kinds: [Int]
        let addresses: [String]
        let reason: String
        /// The request's tags; nil when the kit refuses to make it.
        let tags: [[String]]?

        var testDescription: String { name }

        init(
            _ name: String,
            ids: [String] = [],
            kinds: [Int] = [],
            addresses: [String] = [],
            reason: String = "",
            tags: [[String]]?
        ) {
            self.name = name
            self.ids = ids
            self.kinds = kinds
            self.addresses = addresses
            self.reason = reason
            self.tags = tags
        }
    }

    static let samples = [
        Sample("by-id", ids: [firstID], kinds: [1], tags: [["e", firstID], ["k", "1"]]),
        Sample("by-address", addresses: [listing], tags: [["a", listing], ["k", "30402"]]),
        Sample(
            "by-id-and-address-with-a-reason",
            ids: [firstID],
            addresses: [listing],
            reason: "sold",
            tags: [["e", firstID], ["a", listing], ["k", "30402"]]
        ),
        Sample(
            "by-ids-and-addresses-of-several-kinds",
            ids: [firstID, secondID],
            kinds: [1],
            addresses: [listing, bookmarks],
            tags: [
                ["e", firstID], ["e", secondID], ["a", listing], ["a", bookmarks],
                ["k", "1"], ["k", "10003"], ["k", "30402"]
            ]
        ),
        Sample(
            "each-target-named-once",
            ids: [secondID, firstID, secondID],
            kinds: [30402],
            addresses: [listing, listing],
            tags: [["e", secondID], ["e", firstID], ["a", listing], ["k", "30402"]]
        ),
        Sample("refused-names-nothing", kinds: [1], tags: nil),
        Sample("refused-names-a-deletion", ids: [firstID], kinds: [5], tags: nil),
        Sample("refused-names-a-deletion-among-other-kinds", ids: [firstID], kinds: [1, 5], tags: nil),
        Sample("refused-names-another-authors-address", addresses: [listing, "30402:\(other):bike"], tags: nil),
        Sample("refused-names-no-kind", ids: [firstID], tags: nil)
    ]

    /// A case's input: what the author asks to delete.
    struct Input: Encodable, Sendable {
        let addresses: [String]
        /// The author's public key, in hex.
        let author: String
        let createdAt: Int
        let ids: [String]
        let kinds: [Int]
        let reason: String

        init(_ sample: Sample) {
            addresses = sample.addresses
            author = DeletionVectorTests.author
            createdAt = DeletionVectorTests.newYear
            ids = sample.ids
            kinds = sample.kinds
            reason = sample.reason
        }
    }

    /// What the kit makes of it: the request and what it names, or a refusal.
    struct Expect: Encodable, Sendable {
        /// The request, unsigned, with its ID.
        var event: UnsignedEvent?
        /// What the kit reads back from the request once signed.
        var targets: Targets?
        /// True when the kit refuses to make the request.
        var refused: Bool?
    }

    /// The IDs and the addresses a deletion names, each sorted.
    struct Targets: Encodable, Sendable {
        let addresses: [String]
        let ids: [String]
    }

    /// The request the kit makes for `sample`.
    static func request(for sample: Sample) throws -> UnsignedEvent {
        try UnsignedEvent.deletion(
            of: sample.ids.map { try Event.ID(hexEncoded: $0) },
            kinds: Set(sample.kinds.map { Event.Kind(rawValue: $0) }),
            addresses: sample.addresses.map { try #require(Event.Address(tagValue: $0)) },
            by: authorKey.publicKey,
            reason: sample.reason,
            createdAt: Date(timeIntervalSince1970: TimeInterval(newYear))
        )
    }

    /// What the kit reads back from `request` once it's signed.
    static func targets(of request: UnsignedEvent) throws -> Targets {
        let targets = try #require(try request.signed(with: authorKey).deletionTargets)
        return Targets(
            addresses: targets.addresses.map(\.tagValue).sorted(),
            ids: targets.ids.map { $0.hexEncodedString() }.sorted()
        )
    }

    @Test(arguments: samples)
    func eachSampleIsMadeOrRefusedAsNIP09Says(_ sample: Sample) throws {
        guard let tags = sample.tags else {
            #expect(throws: NostrError.invalidDeletion) { try Self.request(for: sample) }
            return
        }
        let request = try Self.request(for: sample)
        #expect(request.kind == .deletion)
        #expect(request.content == sample.reason)
        #expect(request.tags.map(\.fields) == tags)
        let targets = try Self.targets(of: request)
        #expect(targets.ids == Set(sample.ids).sorted())
        #expect(targets.addresses == Set(sample.addresses).sorted())
    }

    @Test func theDeletionsAreaIsWhatTheKitMakes() throws {
        let cases = try Self.samples.map { sample in
            var expect = Expect()
            if sample.tags == nil {
                expect.refused = true
            } else {
                let request = try Self.request(for: sample)
                expect.event = request
                expect.targets = try Self.targets(of: request)
            }
            return RelayVectors.Case(sample.name, input: Input(sample), expect: expect)
        }
        try RelayVectors.check(area: "deletions", cases)
    }
}
