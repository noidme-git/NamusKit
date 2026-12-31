import Foundation
@testable import NamusKitNostr
import NamusKitTesting
import Testing

/// The relay vectors' `store-rules` area: what a relay keeps and how it answers, for versions of replaceable and
/// addressable events, deletions (NIP-09) and expiry (NIP-40), so a relay's tests can hold it to the rules the kit's
/// ``InMemoryRelay`` keeps. Each sample holds the answers and what's kept worked out by hand from the NIPs and from
/// the words relays commonly answer in; the area's file holds what the in-memory relay makes of the same events. An
/// event that expires once it's kept stays kept, as NIP-40 lets a relay keep it until it deletes it in its own time,
/// so it still keeps out an older version of its thing.
///
/// The events are signed with a fixed auxiliary randomness, so each signature is the same on every run and the file
/// changes only when a case does. Every date is a whole second from 1 January 2026, 00:00:00 UTC.
@Suite(.timeLimit(.minutes(1)))
struct StoreRuleVectorTests {
    /// The key whose events the relay is sent, and another author's: test keys, which protect nothing.
    static let author = PrivateKey(testSeed: "store-rules-author")
    static let other = PrivateKey(testSeed: "store-rules-other")
    /// 1 January 2026, 00:00:00 UTC.
    static let newYear = 1_767_225_600

    /// The answers a relay gives, in the words relays commonly use.
    static let taken = StoreRules.Answer(accepted: true, message: "")
    static let duplicate = StoreRules.Answer(accepted: true, message: "duplicate: have this event")
    static let replaced = StoreRules.Answer(accepted: false, message: "replaced: have newer event")
    static let deleted = StoreRules.Answer(accepted: false, message: "deleted: user requested deletion")
    static let expired = StoreRules.Answer(accepted: false, message: "invalid: event expired")
    static let deletesADeletion = StoreRules.Answer(
        accepted: false,
        message: "invalid: a deletion can't delete a deletion"
    )

    /// One case: the events sent, each `seconds` after the new year, the second the relay is read at, and, worked out
    /// by hand, the relay's answer to each event and the events it keeps then, newest first.
    struct Sample: Sendable {
        let name: String
        let steps: [(seconds: Int, event: Event)]
        let readAt: Int
        let answers: [StoreRules.Answer]
        let stored: [Event]

        /// The case as the area's file holds its input.
        var input: StoreRules.Input {
            StoreRules.Input(
                steps: steps.map { StoreRules.Step(receivedAt: newYear + $0.seconds, event: $0.event) },
                readAt: newYear + readAt
            )
        }
    }

    /// An event by `key`, dated `seconds` after the new year, signed the same way on every run.
    static func event(
        _ content: String = "",
        by key: PrivateKey = author,
        kind: Event.Kind = .textNote,
        tags: [Event.Tag] = [],
        at seconds: Int
    ) throws -> Event {
        let unsigned = UnsignedEvent(
            author: key.publicKey, kind: kind, tags: tags, content: content, createdAt: date(seconds)
        )
        let signature = key.signature(
            for: unsigned.id.rawRepresentation,
            auxiliaryRandomness: [UInt8](repeating: 0, count: 32)
        )
        return try Event(unsigned, signature: signature)
    }

    /// The date `seconds` after the new year.
    static func date(_ seconds: Int) -> Date {
        Date(timeIntervalSince1970: TimeInterval(newYear + seconds))
    }

    /// A listing at `d` tag `identifier`, an addressable event.
    static func listing(_ identifier: String, _ content: String, by key: PrivateKey = author, at seconds: Int,
                        tags: [Event.Tag] = []) throws -> Event {
        try event(content, by: key, kind: .classifiedListing, tags: [.identifier(identifier)] + tags, at: seconds)
    }

    /// A deletion by the author, dated `seconds` after the new year, with the tags a client that doesn't check writes.
    static func deletion(_ tags: [Event.Tag], at seconds: Int) throws -> Event {
        try event(kind: .deletion, tags: tags, at: seconds)
    }

    static func versionSamples() throws -> [Sample] {
        let first = try event("first", kind: .bookmarks, at: 0)
        let second = try event("second", kind: .bookmarks, at: 10)
        let bike = try listing("bike", "first", at: 0)
        let car = try listing("car", "car", at: 5)
        let newerBike = try listing("bike", "second", at: 10)
        let othersBike = try listing("bike", "theirs", by: other, at: 1)
        let tied = try [listing("bike", "one", at: 0), listing("bike", "two", at: 0)]
            .sorted { $0.id.hexEncodedString() < $1.id.hexEncodedString() }
        let (lower, higher) = (tied[0], tied[1])
        let signal = try event("ring", kind: 21_000, at: 0)
        let note = try event("hello", at: 0)
        return [
            Sample(name: "replaceable-keeps-the-newest", steps: [(0, first), (10, second)], readAt: 10,
                   answers: [taken, taken], stored: [second]),
            Sample(name: "replaceable-refuses-an-older-version-after-a-newer-one", steps: [(10, second), (10, first)],
                   readAt: 10, answers: [taken, replaced], stored: [second]),
            Sample(name: "addressable-keeps-the-newest-of-each-address",
                   steps: [(0, bike), (5, car), (10, newerBike), (10, othersBike)], readAt: 10,
                   answers: [taken, taken, taken, taken], stored: [newerBike, car, othersBike]),
            Sample(name: "a-tie-keeps-the-lower-id-that-comes-later", steps: [(0, higher), (0, lower)], readAt: 0,
                   answers: [taken, taken], stored: [lower]),
            Sample(name: "a-tie-refuses-the-higher-id-that-comes-later", steps: [(0, lower), (0, higher)], readAt: 0,
                   answers: [taken, replaced], stored: [lower]),
            Sample(name: "ephemeral-is-never-kept", steps: [(0, signal)], readAt: 0, answers: [taken], stored: []),
            Sample(name: "a-duplicate-is-accepted-and-kept-once", steps: [(0, note), (0, note)], readAt: 0,
                   answers: [taken, duplicate], stored: [note])
        ]
    }

    static func deletionSamples() throws -> [Sample] {
        let note = try event("hello", at: 0)
        let byID = try deletion([.event(note.id), .kind(.textNote)], at: 10)
        let othersNote = try event("theirs", by: other, at: 0)
        let ofOthers = try deletion([.event(othersNote.id), .kind(.textNote)], at: 10)
        let first = try listing("bike", "first", at: 0)
        let address = try #require(first.address)
        let byAddress = try deletion([.address(address), .kind(.classifiedListing)], at: 10)
        let older = try listing("bike", "older", at: 5)
        let sameDate = try listing("bike", "same date", at: 10)
        let newer = try listing("bike", "newer", at: 20)
        let ofTheDeletion = try deletion([.event(byID.id), .kind(.deletion)], at: 20)
        return [
            Sample(name: "a-deletion-by-id-takes-the-authors-event-down-and-keeps-it-out",
                   steps: [(0, note), (10, byID), (20, note)], readAt: 20,
                   answers: [taken, taken, deleted], stored: [byID]),
            Sample(name: "a-deletion-by-id-of-another-authors-event-takes-nothing-down",
                   steps: [(0, othersNote), (10, ofOthers)], readAt: 10,
                   answers: [taken, taken], stored: [ofOthers, othersNote]),
            Sample(name: "a-deletion-by-id-that-comes-first-keeps-the-event-out", steps: [(10, byID), (10, note)],
                   readAt: 10, answers: [taken, deleted], stored: [byID]),
            Sample(name: "a-deletion-by-address-takes-the-versions-up-to-its-date",
                   steps: [(0, first), (10, byAddress), (10, older), (10, sameDate), (20, newer)], readAt: 20,
                   answers: [taken, taken, deleted, deleted, taken], stored: [newer, byAddress]),
            Sample(name: "a-deletion-of-a-deletion-is-refused", steps: [(0, note), (10, byID), (20, ofTheDeletion)],
                   readAt: 20, answers: [taken, taken, deletesADeletion], stored: [byID])
        ]
    }

    static func expirySamples() throws -> [Sample] {
        let expiredOnArrival = try event("gone", tags: [.expiration(date(0))], at: -60)
        let offer = try event("until a minute", tags: [.expiration(date(60))], at: 0)
        let older = try listing("bike", "older", at: 0)
        let expiring = try listing("bike", "newer", at: 10, tags: [.expiration(date(60))])
        return [
            Sample(name: "an-expired-event-is-refused", steps: [(0, expiredOnArrival)], readAt: 0,
                   answers: [expired], stored: []),
            Sample(name: "an-event-is-served-until-its-expiry", steps: [(0, offer)], readAt: 59,
                   answers: [taken], stored: [offer]),
            Sample(name: "an-expired-event-stays-kept", steps: [(0, offer)], readAt: 60,
                   answers: [taken], stored: [offer]),
            Sample(name: "an-expired-version-keeps-out-an-older-one", steps: [(10, expiring), (60, older)],
                   readAt: 60, answers: [taken, replaced], stored: [expiring])
        ]
    }

    static func samples() throws -> [Sample] {
        try versionSamples() + deletionSamples() + expirySamples()
    }

    @Test func eachSampleIsKeptAndAnsweredAsTheNIPsSay() async throws {
        for sample in try Self.samples() {
            let made = await StoreRules.replay(sample.input)
            #expect(made.answers == sample.answers, "\(sample.name)")
            #expect(made.stored == sample.stored.map { $0.id.hexEncodedString() }, "\(sample.name)")
        }
    }

    @Test func theStoreRulesAreaIsWhatTheKitMakes() async throws {
        var cases: [RelayVectors.Case] = []
        for sample in try Self.samples() {
            let made = await StoreRules.replay(sample.input)
            cases.append(RelayVectors.Case(sample.name, input: sample.input, expect: made))
        }
        try RelayVectors.check(area: "store-rules", cases)
    }
}
