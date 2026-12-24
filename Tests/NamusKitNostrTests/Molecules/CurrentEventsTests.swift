import Foundation
import NamusKitNostr
import NamusKitTesting
import Testing

/// The latest version of each thing among events: one event per address for replaceable and addressable kinds, the
/// newest, with ties to the lowest ID (NIP-01); every other event is a thing of its own, under its ID.
struct CurrentEventsTests {
    /// The date the events here are dated from.
    static let start = Date(timeIntervalSince1970: 1_700_000_000)

    /// The moment every event here arrives at, unless a test says otherwise: after every event's date.
    static let now = start.addingTimeInterval(1_000)

    /// The author of most events here.
    static let author = PrivateKey(testSeed: "current-events author")

    /// Someone else.
    static let other = PrivateKey(testSeed: "current-events other")

    /// An event of `kind` by `key`, dated `seconds` after ``start``.
    static func event(
        _ content: String = "",
        kind: Event.Kind = .textNote,
        tags: [Event.Tag] = [],
        by key: PrivateKey = author,
        at seconds: TimeInterval
    ) throws -> Event {
        let date = start.addingTimeInterval(seconds)
        return try UnsignedEvent(author: key.publicKey, kind: kind, tags: tags, content: content, createdAt: date)
            .signed(with: key)
    }

    /// The address of `key`'s events of `kind` with the `d` tag `identifier`.
    static func address(
        _ kind: Event.Kind, _ identifier: String = "", by key: PrivateKey = author
    ) throws -> Event.Address {
        try #require(Event.Address(kind: kind, author: key.publicKey, identifier: identifier))
    }

    // MARK: Keys

    @Test("A newer version of a replaceable event replaces the one at its address")
    func replaceableNewerVersionReplaces() throws {
        var current = CurrentEvents()
        let older = try Self.event("first", kind: .metadata, at: 10)
        let newer = try Self.event("second", kind: .metadata, at: 20)
        #expect(current.apply(older, at: Self.now) == [.added(older)])
        #expect(current.apply(newer, at: Self.now) == [.replaced(old: older.id, new: newer)])
        #expect(current.events == [newer])
        #expect(current.event(at: try Self.address(.metadata)) == newer)
    }

    @Test("Addressable events are one thing per author and d tag, each at its newest version")
    func addressableKeyedByAuthorAndIdentifier() throws {
        var current = CurrentEvents()
        let bike = try Self.event("bike", kind: .applicationData, tags: [.identifier("bike")], at: 10)
        let lamp = try Self.event("lamp", kind: .applicationData, tags: [.identifier("lamp")], at: 20)
        let othersBike = try Self.event(
            "bike", kind: .applicationData, tags: [.identifier("bike")], by: Self.other, at: 30
        )
        let newerBike = try Self.event("bike, sold", kind: .applicationData, tags: [.identifier("bike")], at: 40)
        for event in [bike, lamp, othersBike] {
            #expect(current.apply(event, at: Self.now) == [.added(event)])
        }
        #expect(current.apply(newerBike, at: Self.now) == [.replaced(old: bike.id, new: newerBike)])
        #expect(current.events == [newerBike, othersBike, lamp])
        #expect(current.event(at: try Self.address(.applicationData, "bike")) == newerBike)
        #expect(current.event(at: try Self.address(.applicationData, "bike", by: Self.other)) == othersBike)
        #expect(current.event(at: try Self.address(.applicationData, "desk")) == nil)
    }

    @Test("An addressable event with no d tag is at the address with the empty one")
    func addressableWithoutIdentifier() throws {
        var current = CurrentEvents()
        let untagged = try Self.event("first", kind: .applicationData, at: 10)
        let empty = try Self.event("second", kind: .applicationData, tags: [.identifier("")], at: 20)
        _ = current.apply(untagged, at: Self.now)
        #expect(current.apply(empty, at: Self.now) == [.replaced(old: untagged.id, new: empty)])
        #expect(current.event(at: try Self.address(.applicationData)) == empty)
    }

    @Test("Regular events are each a thing of their own, under their ID, newest first")
    func regularEventsKeyedByID() throws {
        var current = CurrentEvents()
        let first = try Self.event("first", at: 10)
        let second = try Self.event("second", at: 20)
        #expect(current.apply(first, at: Self.now) == [.added(first)])
        #expect(current.apply(second, at: Self.now) == [.added(second)])
        #expect(current.events == [second, first])
    }

    @Test("An older version that arrives later changes nothing, and nor does a replay of either")
    func olderVersionAndReplaysIgnored() throws {
        var current = CurrentEvents()
        let older = try Self.event("first", kind: .metadata, at: 10)
        let newer = try Self.event("second", kind: .metadata, at: 20)
        _ = current.apply(newer, at: Self.now)
        #expect(current.apply(older, at: Self.now) == [])
        #expect(current.apply(newer, at: Self.now) == [])
        #expect(current.apply(older, at: Self.now) == [])
        #expect(current.events == [newer])
    }

    @Test("Of two versions with one date, the one with the lower ID wins, whichever arrives first")
    func equalDatesKeepLowerID() throws {
        let one = try Self.event("one", kind: .metadata, at: 10)
        let two = try Self.event("two", kind: .metadata, at: 10)
        // NIP-01: the lowest ID, first in lexical order of its hex.
        let (lower, higher) = one.id.hexEncodedString() < two.id.hexEncodedString() ? (one, two) : (two, one)

        var higherFirst = CurrentEvents()
        _ = higherFirst.apply(higher, at: Self.now)
        #expect(higherFirst.apply(lower, at: Self.now) == [.replaced(old: higher.id, new: lower)])

        var lowerFirst = CurrentEvents()
        _ = lowerFirst.apply(lower, at: Self.now)
        #expect(lowerFirst.apply(higher, at: Self.now) == [])

        #expect(higherFirst.events == [lower])
        #expect(lowerFirst.events == [lower])
    }

    @Test("An event dated over 15 minutes after it arrives is ignored")
    func farFutureEventIgnored() throws {
        var current = CurrentEvents()
        let arrival = Self.start
        let tooFar = try Self.event("ahead", at: 901)
        let justInTime = try Self.event("soon", at: 900)
        #expect(current.apply(tooFar, at: arrival) == [])
        #expect(current.apply(justInTime, at: arrival) == [.added(justInTime)])
        #expect(current.events == [justInTime])
    }
}
