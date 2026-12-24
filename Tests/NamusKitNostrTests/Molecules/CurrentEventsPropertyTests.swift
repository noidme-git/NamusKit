import Foundation
import NamusKitNostr
import NamusKitTesting
import Testing

/// The order events arrive in doesn't change which are current: the same signed events and deletions (NIP-09), with
/// replays, deletions by their authors and by others, dates that tie or run too far ahead, and expiries (NIP-40) that
/// have passed, pass while the events are there or are still to come, give the same events in every order.
struct CurrentEventsPropertyTests {
    /// The date the events here are dated from.
    static let start = Date(timeIntervalSince1970: 1_700_000_000)

    /// The moment every event arrives at.
    static let now = start.addingTimeInterval(1_000)

    /// A later moment the events are advanced to, so some expire while they're there.
    static let later = start.addingTimeInterval(1_030)

    /// The two authors of the events and deletions.
    static let authors = [PrivateKey(testSeed: "current-events 1"), PrivateKey(testSeed: "current-events 2")]

    @Test("Any order of the same events and deletions gives the same events, at arrival and after time passes")
    func orderOfArrivalDoesNotMatter() throws {
        var kept = 0
        var deleted = 0
        var expired = 0
        for seed: UInt64 in 1...50 {
            var random = SeededRandomNumberGenerator(seed: seed)
            let events = try Self.events(using: &random)
            var reference = CurrentEvents()
            let changes = events.flatMap { reference.apply($0, at: Self.now) }
            deleted += changes.count(where: { if case .removed(_, .deleted) = $0 { true } else { false } })
            kept += reference.events.count
            Self.expectWellFormed(reference, seed: seed)
            let arrived = reference.events
            expired += reference.advance(to: Self.later).count
            for _ in 0..<5 {
                var shuffled = CurrentEvents()
                for event in events.shuffled(using: &random) {
                    _ = shuffled.apply(event, at: Self.now)
                }
                #expect(shuffled.events == arrived, "seed \(seed)")
                _ = shuffled.advance(to: Self.later)
                #expect(shuffled.events == reference.events, "seed \(seed), after time passed")
            }
        }
        // The events exercised every way an event stays, goes or expires.
        #expect(kept > 0)
        #expect(deleted > 0)
        #expect(expired > 0)
    }

    /// Expects what NIP-01 and NIP-09 ask of any set of current events: no deletions among them, one event per
    /// address, found at its address, and the newest first, of equal dates the lowest ID.
    static func expectWellFormed(_ current: CurrentEvents, seed: UInt64) {
        let events = current.events
        #expect(events.allSatisfy { $0.kind != .deletion }, "seed \(seed)")
        let addresses = events.compactMap(\.address)
        #expect(Set(addresses).count == addresses.count, "seed \(seed)")
        for event in events {
            if let address = event.address {
                #expect(current.event(at: address) == event, "seed \(seed)")
            }
        }
        for (first, second) in zip(events, events.dropFirst()) {
            let isInOrder = first.createdAt == second.createdAt
                ? first.id.hexEncodedString() < second.id.hexEncodedString()
                : first.createdAt > second.createdAt
            #expect(isInOrder, "seed \(seed)")
        }
    }

    /// Twelve signed events of a few things by the two authors: notes, which are each their own thing, profiles, one
    /// per author, and app data under two `d` tags. Then four deletions, by ID or address, half by the target's
    /// author and half by either, and three replays of any of them.
    static func events(using random: inout SeededRandomNumberGenerator) throws -> [Event] {
        var versions: [Event] = []
        for index in 1...12 {
            let key = authors[Int.random(in: 0..<authors.count, using: &random)]
            // A few dates, so some tie; now is 1,000 and the allowed skew 900 s, so 1,950 is too far ahead.
            let date = [100, 200, 200, 300, 1_950][Int.random(in: 0..<5, using: &random)]
            // No expiry, one past before arrival, one between arrival and later, or one after later.
            let expiries: [TimeInterval?] = [nil, 990, 1_020, 2_000]
            let expiry = expiries[Int.random(in: 0..<expiries.count, using: &random)]
            var tags = expiry.map { [Event.Tag.expiration(start.addingTimeInterval($0))] } ?? []
            let kind: Event.Kind
            switch Int.random(in: 0..<3, using: &random) {
            case 0:
                kind = .textNote
            case 1:
                kind = .metadata
            default:
                kind = .applicationData
                tags.append(.identifier(Bool.random(using: &random) ? "bike" : "lamp"))
            }
            let event = UnsignedEvent(
                author: key.publicKey, kind: kind, tags: tags, content: "version \(index)",
                createdAt: start.addingTimeInterval(TimeInterval(date))
            )
            versions.append(try event.signed(with: key))
        }
        var events = versions
        for index in 1...4 {
            let target = versions[Int.random(in: 0..<versions.count, using: &random)]
            let targetsAuthor = try #require(authors.first { $0.publicKey == target.author })
            let key = Bool.random(using: &random) ? targetsAuthor : authors[Int.random(in: 0..<2, using: &random)]
            let date = [150, 200, 250, 1_950][Int.random(in: 0..<4, using: &random)]
            let byAddress = Bool.random(using: &random)
            let named = target.address.flatMap { byAddress ? Event.Tag.address($0) : nil } ?? .event(target.id)
            // Written by hand, as a stranger might: the kit's builder refuses another author's address.
            let deletion = UnsignedEvent(
                author: key.publicKey, kind: .deletion, tags: [named, .kind(target.kind)], content: "deletion \(index)",
                createdAt: start.addingTimeInterval(TimeInterval(date))
            )
            events.append(try deletion.signed(with: key))
        }
        for _ in 0..<3 {
            events.append(events[Int.random(in: 0..<events.count, using: &random)])
        }
        return events
    }
}
