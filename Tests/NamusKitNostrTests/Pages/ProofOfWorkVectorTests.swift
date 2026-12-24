import Foundation
@testable import NamusKitNostr
import NamusKitTesting
import Testing

/// The relay vectors' `proof-of-work` area: how the kit scores work on an event (NIP-13), so a relay's proof-of-work
/// rule counts it as the kits do. IDs come with the zero bits they begin with; events with their ID, what their nonce
/// tag commits and the credit the two give, among them one the kit mined itself.
@Suite(.timeLimit(.minutes(1)))
struct ProofOfWorkVectorTests {
    /// An ID, and the zero bits its hex shows it begins with.
    struct IDSample: Sendable, CustomTestStringConvertible {
        let name: String
        let hex: String
        let bits: Int

        var testDescription: String { name }
    }

    static let ids = [
        IDSample(
            name: "id-nip-13-example-36-bits",
            hex: "000000000e9d97a1ab09fc381030b346cdd7a142ad57e6df0b46dc9bef6c7e2d",
            bits: 36
        ),
        IDSample(name: "id-nip-13-example-10-bits", hex: "002f" + String(repeating: "f", count: 60), bits: 10),
        IDSample(name: "id-no-zero-bits", hex: "8" + String(repeating: "0", count: 63), bits: 0),
        IDSample(name: "id-one-zero-bit", hex: "7" + String(repeating: "f", count: 63), bits: 1),
        IDSample(name: "id-a-whole-zero-byte", hex: "00ff" + String(repeating: "0", count: 60), bits: 8),
        IDSample(name: "id-all-zero-bits", hex: String(repeating: "0", count: 64), bits: 256)
    ]

    /// The made-up author of every event here, and the day they're dated: 1 January 2026, 00:00 UTC.
    static let author = PrivateKey(testSeed: "relay-vectors-proof-of-work")
    static let date = Date(timeIntervalSince1970: 1_767_225_600)

    /// An unsigned note by ``author`` on ``date``.
    static func note(_ content: String, tags: [Event.Tag] = []) -> UnsignedEvent {
        UnsignedEvent(author: author.publicKey, kind: .textNote, tags: tags, content: content, createdAt: date)
    }

    /// A note by ``author`` with the tags `tags` makes for a nonce, tried with one nonce after another until its ID
    /// begins with `bits` zero bits or more: work its nonce tag doesn't earn all of, so a relay that credits the ID
    /// alone, or reads the tag otherwise than the kit, gives another credit.
    static func worked(_ content: String, bits: Int, tags: (String) -> [Event.Tag]) -> UnsignedEvent {
        var nonce = 0
        while true {
            let candidate = note(content, tags: tags(String(nonce)))
            if ProofOfWork.leadingZeroBits(of: candidate.id) >= bits {
                return candidate
            }
            nonce += 1
        }
    }

    /// The events whose credit the area holds, by name: hand-made nonce tags, some worked by ``worked(_:bits:tags:)``,
    /// and work the kit mined. The clock never moves, so mining never runs out of time and its nonces are the same on
    /// every run.
    static func events() async throws -> [(name: String, event: UnsignedEvent)] {
        let mined = await ProofOfWork().mine(note("a note mined at the usual target"), clock: ManualClock())
        // The first of a few notes mined at 4 bits whose ID happens to begin with more.
        var beyond: UnsignedEvent?
        for count in 1...16 where beyond == nil {
            let candidate = await ProofOfWork(targetBits: 4).mine(note("a lucky note \(count)"), clock: ManualClock())
            beyond = ProofOfWork.leadingZeroBits(of: candidate.id) > 4 ? candidate : nil
        }
        return [
            ("event-without-a-nonce-tag", note("a note without work")),
            ("event-mined-by-the-kit-at-8-bits", mined),
            ("event-whose-id-beats-its-commitment", try #require(beyond)),
            ("event-committing-more-than-its-id-has", note("a boastful note", tags: [nonce("0", "32")])),
            ("event-whose-nonce-tag-commits-no-target", note("a note without a target", tags: [nonce("0")])),
            (
                "event-whose-target-isnt-a-number",
                worked("a note with a word for a target", bits: 8) { [nonce($0, "eight")] }
            ),
            ("event-whose-target-has-a-sign", note("a note with a signed target", tags: [nonce("0", "+8")])),
            (
                "event-with-two-nonce-tags-the-first-counts",
                worked("a note with two nonce tags", bits: 8) { [nonce($0, "4"), nonce("1", "16")] }
            )
        ]
    }

    static func nonce(_ values: String...) -> Event.Tag {
        Event.Tag("nonce", values)
    }

    @Test(arguments: ids)
    func eachIDBeginsWithTheBitsItsHexShows(_ sample: IDSample) throws {
        #expect(ProofOfWork.leadingZeroBits(of: try Event.ID(hexEncoded: sample.hex)) == sample.bits)
    }

    @Test("No event's credit is what its ID alone, or its committed target alone, would give")
    func eachEventTellsTheCreditFromAPartOfIt() async throws {
        for (name, unsigned) in try await Self.events() {
            let event = try unsigned.signed(with: Self.author)
            let credit = ProofOfWork.credit(of: event)
            let parts = [ProofOfWork.leadingZeroBits(of: event.id), ProofOfWork.committedTarget(in: event.tags)]
                .compactMap(\.self)
            #expect(parts.contains { $0 != credit }, "\(name) gives \(credit), as a relay reading one part would")
        }
    }

    @Test func theProofOfWorkAreaIsWhatTheKitMakes() async throws {
        let idCases = try Self.ids.map { sample in
            let id = try Event.ID(hexEncoded: sample.hex)
            return RelayVectors.Case(
                sample.name,
                input: ["id": sample.hex],
                expect: ["leadingZeroBits": ProofOfWork.leadingZeroBits(of: id)]
            )
        }
        let eventCases = try await Self.events().map { name, unsigned in
            let event = try unsigned.signed(with: Self.author)
            return RelayVectors.Case(
                name,
                input: ["event": EventFields(event)],
                expect: Score(
                    committed: ProofOfWork.committedTarget(in: event.tags),
                    credit: ProofOfWork.credit(of: event),
                    id: event.id.hexEncodedString(),
                    leadingZeroBits: ProofOfWork.leadingZeroBits(of: event.id)
                )
            )
        }
        try RelayVectors.check(area: "proof-of-work", idCases + eventCases)
    }
}

/// The five fields of an event its ID covers, as NIP-01 names them: what a relay works the ID out from.
private struct EventFields: Encodable, Sendable {
    let pubkey: String
    let createdAt: Int
    let kind: Int
    let tags: [[String]]
    let content: String

    enum CodingKeys: String, CodingKey {
        case pubkey, createdAt = "created_at", kind, tags, content
    }

    init(_ event: Event) {
        pubkey = event.author.hexEncodedString()
        createdAt = Int(event.createdAt.timeIntervalSince1970)
        kind = event.kind.rawValue
        tags = event.tags.map(\.fields)
        content = event.content
    }
}

/// How the kit scores an event: its ID and the zero bits it begins with, the target its first nonce tag commits, absent
/// when it commits none, and the credit.
private struct Score: Encodable, Sendable {
    let committed: Int?
    let credit: Int
    let id: String
    let leadingZeroBits: Int
}
