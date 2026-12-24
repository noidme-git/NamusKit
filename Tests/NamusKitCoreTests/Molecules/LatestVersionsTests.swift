import Foundation
import NamusKitCore
import Testing

/// The latest version of each thing: the newest date wins, equal dates keep the lowest ID, and what arrives late or
/// twice changes nothing.
struct LatestVersionsTests {
    /// The moment every update here arrives at, unless a test says otherwise.
    static let now = Date(timeIntervalSince1970: 1_000)

    @Test("A newer version of a thing replaces the one there")
    func newerVersionReplaces() {
        var latest = LatestVersions<Note>()
        let first = Note("a", id: 2, at: 10)
        let second = Note("a", id: 1, at: 20)
        #expect(latest.apply(.version(first), at: Self.now) == [.added(first)])
        #expect(latest.apply(.version(second), at: Self.now) == [.replaced(old: first, new: second)])
        #expect(latest.versions == [second])
        #expect(latest.version(for: "a") == second)
    }

    @Test("An older version that arrives later changes nothing, and nor does a replay of it")
    func olderVersionIgnored() {
        var latest = LatestVersions<Note>()
        let newer = Note("a", id: 1, at: 20)
        let older = Note("a", id: 2, at: 10)
        _ = latest.apply(.version(newer), at: Self.now)
        #expect(latest.apply(.version(older), at: Self.now) == [])
        #expect(latest.apply(.version(older), at: Self.now) == [])
        #expect(latest.versions == [newer])
    }

    @Test("Of two versions with one date, the one with the lower ID wins, whichever arrives first")
    func equalDatesKeepLowerID() {
        let lower = Note("a", id: 3, at: 10)
        let higher = Note("a", id: 5, at: 10)

        var higherFirst = LatestVersions<Note>()
        _ = higherFirst.apply(.version(higher), at: Self.now)
        #expect(higherFirst.apply(.version(lower), at: Self.now) == [.replaced(old: higher, new: lower)])

        var lowerFirst = LatestVersions<Note>()
        _ = lowerFirst.apply(.version(lower), at: Self.now)
        #expect(lowerFirst.apply(.version(higher), at: Self.now) == [])

        #expect(higherFirst.versions == [lower])
        #expect(lowerFirst.versions == [lower])
    }

    @Test("A version that's already there is ignored")
    func duplicateIgnored() {
        var latest = LatestVersions<Note>()
        let note = Note("a", id: 1, at: 10)
        _ = latest.apply(.version(note), at: Self.now)
        #expect(latest.apply(.version(note), at: Self.now) == [])
        #expect(latest.versions == [note])
    }

    @Test("The versions run newest first, and equal dates by the lower ID")
    func versionsNewestFirst() {
        var latest = LatestVersions<Note>()
        let notes = [
            Note("a", id: 4, at: 10), Note("b", id: 9, at: 30), Note("c", id: 7, at: 20), Note("d", id: 2, at: 20)
        ]
        for note in notes {
            _ = latest.apply(.version(note), at: Self.now)
        }
        #expect(latest.versions.map(\.key) == ["b", "d", "c", "a"])
        #expect(latest.version(for: "e") == nil)
    }

    // MARK: Deletions

    @Test("A deletion by ID removes that version, and a replay of it stays gone")
    func deletionByIDRemovesAndTombstones() {
        var latest = LatestVersions<Note>()
        let note = Note("a", id: 1, at: 10)
        _ = latest.apply(.version(note), at: Self.now)
        let deletion = LatestVersions<Note>.Deletion(ids: [1], by: "author", at: Date(timeIntervalSince1970: 11))
        #expect(latest.apply(.deletion(deletion), at: Self.now) == [.removed(note, .deleted)])
        #expect(latest.apply(.version(note), at: Self.now) == [])
        #expect(latest.versions == [])
    }

    @Test("A deletion by ID that arrives before its version keeps the version out")
    func deletionBeforeItsVersion() {
        var latest = LatestVersions<Note>()
        let deletion = LatestVersions<Note>.Deletion(ids: [1], by: "author", at: Date(timeIntervalSince1970: 11))
        #expect(latest.apply(.deletion(deletion), at: Self.now) == [])
        #expect(latest.apply(.version(Note("a", id: 1, at: 10)), at: Self.now) == [])
        #expect(latest.versions == [])
    }

    @Test("A deletion by key removes the versions dated up to it, and keeps out those that arrive later")
    func addressDeletionRemovesUpToItsDate() {
        var latest = LatestVersions<Note>()
        let note = Note("a", id: 1, at: 10)
        _ = latest.apply(.version(note), at: Self.now)
        let deletion = LatestVersions<Note>.Deletion(keys: ["a"], by: "author", at: Date(timeIntervalSince1970: 15))
        #expect(latest.apply(.deletion(deletion), at: Self.now) == [.removed(note, .deleted)])
        #expect(latest.apply(.version(Note("a", id: 2, at: 12)), at: Self.now) == [])
        #expect(latest.apply(.version(Note("a", id: 3, at: 15)), at: Self.now) == [])
        #expect(latest.versions == [])
    }

    @Test("A version dated after a deletion by key comes back")
    func republishAfterDeletionComesBack() {
        var latest = LatestVersions<Note>()
        let deletion = LatestVersions<Note>.Deletion(keys: ["a"], by: "author", at: Date(timeIntervalSince1970: 15))
        _ = latest.apply(.deletion(deletion), at: Self.now)
        let republished = Note("a", id: 2, at: 16)
        #expect(latest.apply(.version(republished), at: Self.now) == [.added(republished)])
        #expect(latest.versions == [republished])
    }

    @Test("Of a key's deletions, the latest counts")
    func latestKeyDeletionCounts() {
        var latest = LatestVersions<Note>()
        let later = LatestVersions<Note>.Deletion(keys: ["a"], by: "author", at: Date(timeIntervalSince1970: 15))
        let earlier = LatestVersions<Note>.Deletion(keys: ["a"], by: "author", at: Date(timeIntervalSince1970: 12))
        _ = latest.apply(.deletion(later), at: Self.now)
        _ = latest.apply(.deletion(earlier), at: Self.now)
        #expect(latest.apply(.version(Note("a", id: 2, at: 14)), at: Self.now) == [])
        #expect(latest.versions == [])
    }

    @Test("A deletion by someone other than a version's author changes nothing, before or after the version")
    func deletionByAnotherAuthorIgnored() {
        let note = Note("a", id: 1, at: 10)
        let deletion = LatestVersions<Note>.Deletion(
            ids: [1], keys: ["a"], by: "someone else", at: Date(timeIntervalSince1970: 15)
        )

        var versionFirst = LatestVersions<Note>()
        _ = versionFirst.apply(.version(note), at: Self.now)
        #expect(versionFirst.apply(.deletion(deletion), at: Self.now) == [])

        var deletionFirst = LatestVersions<Note>()
        _ = deletionFirst.apply(.deletion(deletion), at: Self.now)
        #expect(deletionFirst.apply(.version(note), at: Self.now) == [.added(note)])

        #expect(versionFirst.versions == [note])
        #expect(deletionFirst.versions == [note])
    }

    @Test("A thing whose newest version is deleted has none current, whether the older one arrives before or after")
    func deletedNewestVersionKeepsOlderOut() {
        let older = Note("a", id: 1, at: 10)
        let newer = Note("a", id: 2, at: 20)
        let deletion = LatestVersions<Note>.Deletion(ids: [2], by: "author", at: Date(timeIntervalSince1970: 21))

        var deletedThere = LatestVersions<Note>()
        _ = deletedThere.apply(.version(older), at: Self.now)
        _ = deletedThere.apply(.version(newer), at: Self.now)
        #expect(deletedThere.apply(.deletion(deletion), at: Self.now) == [.removed(newer, .deleted)])
        #expect(deletedThere.apply(.version(older), at: Self.now) == [])

        var deletedFirst = LatestVersions<Note>()
        _ = deletedFirst.apply(.deletion(deletion), at: Self.now)
        _ = deletedFirst.apply(.version(older), at: Self.now)
        #expect(deletedFirst.apply(.version(newer), at: Self.now) == [.removed(older, .deleted)])

        #expect(deletedThere.versions == [])
        #expect(deletedFirst.versions == [])
    }

    // MARK: Time, expiry and bounds

    @Test("A version or deletion dated past now and the allowed skew is ignored, and one dated at the limit counts")
    func beyondSkewIgnored() {
        var latest = LatestVersions<Note>(policy: .init(allowedClockSkew: .seconds(900)))
        #expect(latest.apply(.version(Note("a", id: 1, at: 1_901)), at: Self.now) == [])
        let atLimit = Note("b", id: 2, at: 1_900)
        #expect(latest.apply(.version(atLimit), at: Self.now) == [.added(atLimit)])

        let future = LatestVersions<Note>.Deletion(keys: ["c"], by: "author", at: Date(timeIntervalSince1970: 1_901))
        _ = latest.apply(.deletion(future), at: Self.now)
        let after = Note("c", id: 3, at: 1_500)
        #expect(latest.apply(.version(after), at: Self.now) == [.added(after)])
    }

    @Test("A version that has expired when it arrives is ignored, and stays out")
    func expiredOnArrivalIgnored() {
        var latest = LatestVersions<Note>()
        let note = Note("a", id: 1, at: 10, until: 1_000)
        #expect(latest.apply(.version(note), at: Self.now) == [])
        #expect(latest.apply(.version(note), at: Date(timeIntervalSince1970: 500)) == [])
        #expect(latest.versions == [])
    }

    @Test("A newer version that has expired when it arrives takes the older one with it")
    func expiredNewerVersionRemovesOlder() {
        var latest = LatestVersions<Note>()
        let older = Note("a", id: 1, at: 10)
        _ = latest.apply(.version(older), at: Self.now)
        let expired = Note("a", id: 2, at: 20, until: 900)
        #expect(latest.apply(.version(expired), at: Self.now) == [.removed(older, .expired)])
        #expect(latest.apply(.version(older), at: Self.now) == [])
        #expect(latest.versions == [])
    }

    @Test("Advancing time removes the versions that expired by then, and only those")
    func advanceRemovesAtExpiry() {
        var latest = LatestVersions<Note>()
        let sooner = Note("a", id: 1, at: 10, until: 1_100)
        let later = Note("b", id: 2, at: 20, until: 1_200)
        let lasting = Note("c", id: 3, at: 30)
        for note in [sooner, later, lasting] {
            _ = latest.apply(.version(note), at: Self.now)
        }
        #expect(latest.advance(to: Date(timeIntervalSince1970: 1_099)) == [])
        #expect(latest.advance(to: Date(timeIntervalSince1970: 1_100)) == [.removed(sooner, .expired)])
        #expect(latest.versions == [lasting, later])
    }

    @Test("A replay of a version that expired stays out, even dated before its expiry")
    func replayOfExpiredIgnored() {
        var latest = LatestVersions<Note>()
        let note = Note("a", id: 1, at: 10, until: 1_100)
        _ = latest.apply(.version(note), at: Self.now)
        _ = latest.advance(to: Date(timeIntervalSince1970: 1_100))
        #expect(latest.apply(.version(note), at: Self.now) == [])
        #expect(latest.versions == [])
    }

    @Test("The next expiry is the earliest of the versions there")
    func nextExpirationIsEarliest() {
        var latest = LatestVersions<Note>()
        #expect(latest.nextExpirationDate == nil)
        let notes = [
            Note("a", id: 1, at: 10, until: 1_300), Note("b", id: 2, at: 20, until: 1_200), Note("c", id: 3, at: 30)
        ]
        for note in notes {
            _ = latest.apply(.version(note), at: Self.now)
        }
        #expect(latest.nextExpirationDate == Date(timeIntervalSince1970: 1_200))
    }

    @Test("Past their capacity, the oldest deletions are forgotten first, by ID and by key")
    func tombstonesBounded() {
        var latest = LatestVersions<Note>(policy: .init(tombstoneCapacity: 2))
        for id in 1...3 {
            let deletion = LatestVersions<Note>.Deletion(ids: [id], by: "author", at: Date(timeIntervalSince1970: 11))
            _ = latest.apply(.deletion(deletion), at: Self.now)
        }
        for key in ["d", "e", "f"] {
            let deletion = LatestVersions<Note>.Deletion(keys: [key], by: "author", at: Date(timeIntervalSince1970: 15))
            _ = latest.apply(.deletion(deletion), at: Self.now)
        }
        let first = Note("a", id: 1, at: 10)
        let firstKey = Note("d", id: 4, at: 10)
        #expect(latest.apply(.version(first), at: Self.now) == [.added(first)])
        #expect(latest.apply(.version(Note("c", id: 3, at: 10)), at: Self.now) == [])
        #expect(latest.apply(.version(firstKey), at: Self.now) == [.added(firstKey)])
        #expect(latest.apply(.version(Note("f", id: 6, at: 10)), at: Self.now) == [])
    }

    @Test("Past the capacity, the oldest version goes, and a version older than every one there isn't kept")
    func capacityKeepsNewest() {
        var latest = LatestVersions<Note>(policy: .init(capacity: 2))
        let oldest = Note("a", id: 1, at: 10)
        let newest = Note("b", id: 2, at: 30)
        let middle = Note("c", id: 3, at: 20)
        _ = latest.apply(.version(oldest), at: Self.now)
        _ = latest.apply(.version(newest), at: Self.now)
        #expect(latest.apply(.version(middle), at: Self.now) == [.added(middle), .removed(oldest, .overCapacity)])
        #expect(latest.apply(.version(Note("d", id: 4, at: 5)), at: Self.now) == [])
        #expect(latest.versions == [newest, middle])
    }
}

/// A thing with versions, keyed by a name of its own: a note one author keeps editing.
struct Note: Versioned, Hashable {
    var key: String
    var id: Int
    var author: String
    var date: Date
    var expirationDate: Date?

    /// A note dated `seconds` after 1970, by `author`, until `expiry` seconds after 1970 if given.
    init(
        _ key: String, id: Int, at seconds: TimeInterval,
        by author: String = "author", until expiry: TimeInterval? = nil
    ) {
        self.key = key
        self.id = id
        self.author = author
        date = Date(timeIntervalSince1970: seconds)
        expirationDate = expiry.map(Date.init(timeIntervalSince1970:))
    }

    var versionKey: String { key }
    var versionID: Int { id }
    var versionAuthor: String { author }
    var versionDate: Date { date }
    var versionExpirationDate: Date? { expirationDate }
}
