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

    /// `key`'s deletion (NIP-09) of the events `ids` names, of `kinds`, and of the versions at `addresses`, dated
    /// `seconds` after ``start``.
    static func deletion(
        of ids: [Event.ID] = [],
        kinds: Set<Event.Kind> = [],
        addresses: [Event.Address] = [],
        by key: PrivateKey = author,
        at seconds: TimeInterval
    ) throws -> Event {
        let date = start.addingTimeInterval(seconds)
        let deletion = try UnsignedEvent.deletion(
            of: ids, kinds: kinds, addresses: addresses, by: key.publicKey, createdAt: date
        )
        return try deletion.signed(with: key)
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

// MARK: Deletions

extension CurrentEventsTests {
    @Test("Its author's deletion by ID removes an event, which stays gone when it arrives again")
    func deletionByIDRemoves() throws {
        var current = CurrentEvents()
        let note = try Self.event("hello", at: 10)
        let deletion = try Self.deletion(of: [note.id], kinds: [.textNote], at: 20)
        _ = current.apply(note, at: Self.now)
        #expect(current.apply(deletion, at: Self.now) == [.removed(note.id, .deleted)])
        #expect(current.apply(note, at: Self.now) == [])
        #expect(current.events == [])
    }

    @Test("A deletion that arrives before its event keeps the event out")
    func deletionBeforeItsEvent() throws {
        var current = CurrentEvents()
        let note = try Self.event("hello", at: 10)
        let deletion = try Self.deletion(of: [note.id], kinds: [.textNote], at: 20)
        #expect(current.apply(deletion, at: Self.now) == [])
        #expect(current.apply(note, at: Self.now) == [])
        #expect(current.events == [])
    }

    @Test("A deletion by ID from anyone but the event's author is ignored, whenever it arrives")
    func deletionByIDFromAnotherAuthorIgnored() throws {
        let note = try Self.event("hello", at: 10)
        let deletion = try Self.deletion(of: [note.id], kinds: [.textNote], by: Self.other, at: 20)

        var deletionLast = CurrentEvents()
        _ = deletionLast.apply(note, at: Self.now)
        #expect(deletionLast.apply(deletion, at: Self.now) == [])

        var deletionFirst = CurrentEvents()
        _ = deletionFirst.apply(deletion, at: Self.now)
        #expect(deletionFirst.apply(note, at: Self.now) == [.added(note)])

        #expect(deletionLast.events == [note])
        #expect(deletionFirst.events == [note])
    }

    @Test("A deletion by address removes the versions dated up to its date, and a newer version comes back")
    func deletionByAddressRemovesUpToItsDate() throws {
        var current = CurrentEvents()
        let address = try Self.address(.applicationData, "bike")
        let older = try Self.event("bike", kind: .applicationData, tags: [.identifier("bike")], at: 10)
        let deleted = try Self.event("bike, again", kind: .applicationData, tags: [.identifier("bike")], at: 20)
        let newer = try Self.event("bike, back", kind: .applicationData, tags: [.identifier("bike")], at: 30)
        let deletion = try Self.deletion(addresses: [address], at: 20)
        _ = current.apply(deleted, at: Self.now)
        #expect(current.apply(deletion, at: Self.now) == [.removed(deleted.id, .deleted)])
        // An older copy from another relay stays out, as does the deleted version itself.
        #expect(current.apply(older, at: Self.now) == [])
        #expect(current.apply(deleted, at: Self.now) == [])
        #expect(current.event(at: address) == nil)
        #expect(current.apply(newer, at: Self.now) == [.added(newer)])
        #expect(current.event(at: address) == newer)
    }

    @Test("A deletion by address that's older than the version there leaves it")
    func olderDeletionByAddressLeavesNewerVersion() throws {
        var current = CurrentEvents()
        let address = try Self.address(.metadata)
        let profile = try Self.event("profile", kind: .metadata, at: 30)
        _ = current.apply(profile, at: Self.now)
        #expect(current.apply(try Self.deletion(addresses: [address], at: 20), at: Self.now) == [])
        #expect(current.event(at: address) == profile)
    }

    @Test("A deletion naming another author's address is ignored")
    func deletionOfAnotherAuthorsAddressIgnored() throws {
        var current = CurrentEvents()
        let address = try Self.address(.applicationData, "bike")
        let bike = try Self.event("bike", kind: .applicationData, tags: [.identifier("bike")], at: 10)
        // The kit's builder refuses another author's address, so this one is written by hand, as a stranger might.
        let deletion = try UnsignedEvent(
            author: Self.other.publicKey, kind: .deletion, tags: [.address(address), .kind(.applicationData)],
            createdAt: Self.start.addingTimeInterval(20)
        ).signed(with: Self.other)
        _ = current.apply(bike, at: Self.now)
        #expect(current.apply(deletion, at: Self.now) == [])
        #expect(current.event(at: address) == bike)
    }

    @Test("A replaceable event deleted by ID leaves no version there until a newer one arrives")
    func versionDeletedByIDKeepsOlderOut() throws {
        var current = CurrentEvents()
        let address = try Self.address(.metadata)
        let older = try Self.event("first", kind: .metadata, at: 10)
        let latest = try Self.event("second", kind: .metadata, at: 20)
        let newer = try Self.event("third", kind: .metadata, at: 30)
        _ = current.apply(latest, at: Self.now)
        #expect(current.apply(try Self.deletion(of: [latest.id], kinds: [.metadata], at: 25), at: Self.now)
            == [.removed(latest.id, .deleted)])
        #expect(current.apply(older, at: Self.now) == [])
        #expect(current.event(at: address) == nil)
        #expect(current.apply(newer, at: Self.now) == [.added(newer)])
    }

    @Test("A deletion is never one of the events")
    func deletionIsNotAnEvent() throws {
        var current = CurrentEvents()
        let note = try Self.event("hello", at: 10)
        #expect(current.apply(try Self.deletion(of: [note.id], kinds: [.textNote], at: 20), at: Self.now) == [])
        #expect(current.events == [])
    }

    @Test(
        "A deletion is remembered among the last 4,096 IDs deleted, a stranger's too; past that, its event comes in",
        arguments: zip([4_095, 4_096], [false, true])
    )
    func deletedIDsRememberedUpToTheBound(laterIDs: Int, comesIn: Bool) throws {
        var current = CurrentEvents()
        let note = try Self.event("hello", at: 10)
        _ = current.apply(try Self.deletion(of: [note.id], kinds: [.textNote], at: 20), at: Self.now)
        // An ID doesn't say whose event it names until that event arrives, so a stranger's IDs count as well.
        let ids = try (0..<laterIDs).map { index in
            let bytes = [UInt8(index >> 8), UInt8(index & 0xFF)] + [UInt8](repeating: 0xEE, count: 30)
            return try Event.ID(rawRepresentation: bytes)
        }
        _ = current.apply(try Self.deletion(of: ids, kinds: [.textNote], by: Self.other, at: 30), at: Self.now)
        #expect(current.apply(note, at: Self.now) == (comesIn ? [.added(note)] : []))
    }
}

// MARK: Expiry

extension CurrentEventsTests {
    @Test("An event that expires while it's there leaves at its expiry, and stays out when it arrives again")
    func expiresWhileThere() throws {
        var current = CurrentEvents()
        let expiry = Self.start.addingTimeInterval(2_000)
        let note = try Self.event("for a while", tags: [.expiration(expiry)], at: 10)
        #expect(current.apply(note, at: Self.now) == [.added(note)])
        #expect(current.nextExpirationDate == expiry)
        #expect(current.advance(to: expiry.addingTimeInterval(-1)) == [])
        #expect(current.advance(to: expiry) == [.removed(note.id, .expired)])
        #expect(current.events == [])
        #expect(current.nextExpirationDate == nil)
        #expect(current.apply(note, at: Self.now) == [])
    }

    @Test("An event that has expired when it arrives is ignored")
    func expiredOnArrivalIgnored() throws {
        var current = CurrentEvents()
        let note = try Self.event("gone", tags: [.expiration(Self.now)], at: 10)
        #expect(current.apply(note, at: Self.now) == [])
        #expect(current.events == [])
    }

    @Test("When a thing's latest version expires, an older copy stays out and a newer version comes back")
    func expiredVersionKeepsOlderOut() throws {
        var current = CurrentEvents()
        let address = try Self.address(.applicationData, "bike")
        let expiry = Self.start.addingTimeInterval(2_000)
        let older = try Self.event("bike", kind: .applicationData, tags: [.identifier("bike")], at: 10)
        let expiring = try Self.event(
            "bike, for a while", kind: .applicationData, tags: [.identifier("bike"), .expiration(expiry)], at: 20
        )
        let newer = try Self.event("bike, back", kind: .applicationData, tags: [.identifier("bike")], at: 30)
        _ = current.apply(expiring, at: Self.now)
        #expect(current.advance(to: expiry) == [.removed(expiring.id, .expired)])
        #expect(current.apply(older, at: expiry) == [])
        #expect(current.event(at: address) == nil)
        #expect(current.apply(newer, at: expiry) == [.added(newer)])
    }

    @Test("The next expiry is the earliest of the events there, and an unreadable one counts as none")
    func nextExpirationIsEarliest() throws {
        var current = CurrentEvents()
        let early = Self.start.addingTimeInterval(2_000)
        let late = Self.start.addingTimeInterval(3_000)
        let unreadable = try Self.event("never", tags: [Event.Tag("expiration", ["soon"])], at: 10)
        #expect(current.nextExpirationDate == nil)
        _ = current.apply(unreadable, at: Self.now)
        #expect(current.nextExpirationDate == nil)
        _ = current.apply(try Self.event("late", tags: [.expiration(late)], at: 20), at: Self.now)
        _ = current.apply(try Self.event("early", tags: [.expiration(early)], at: 30), at: Self.now)
        #expect(current.nextExpirationDate == early)
        _ = current.advance(to: late)
        #expect(current.events == [unreadable])
    }
}
