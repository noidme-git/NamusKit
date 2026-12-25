import Foundation
import NamusKitCore
import Testing

/// How a writer dates its writes at a thing's key: a new version after the latest write there, a second on when the
/// clock hasn't moved that far, and a deletion no earlier than the latest version, so each takes effect under
/// ``LatestVersions``' rules however soon it follows the one before.
struct VersionDatingTests {
    /// The moment the writes here are made at, unless a test says otherwise.
    static let now = Date(timeIntervalSince1970: 1_000)

    /// The date `seconds` after ``now``.
    static func at(_ seconds: TimeInterval) -> Date {
        now.addingTimeInterval(seconds)
    }

    @Test("A new version is dated when it's made, once a second has passed since the latest write at its key")
    func versionAtItsMoment() {
        #expect(VersionDating.version(after: nil, madeAt: Self.now) == Self.now)
        #expect(VersionDating.version(after: Self.at(-1), madeAt: Self.now) == Self.now)
        #expect(VersionDating.version(after: Self.at(-60), madeAt: Self.at(0.5)) == Self.at(0.5))
    }

    @Test("A version made less than a second after the latest write, or before it, is dated a second after it")
    func versionASecondOn() {
        #expect(VersionDating.version(after: Self.now, madeAt: Self.now) == Self.at(1))
        #expect(VersionDating.version(after: Self.now, madeAt: Self.at(0.5)) == Self.at(1))
        #expect(VersionDating.version(after: Self.at(3), madeAt: Self.now) == Self.at(4))
    }

    @Test("A deletion is dated when it's made, or with the latest version when that's later, so it takes it")
    func deletionCoversTheLatest() {
        #expect(VersionDating.deletion(covering: nil, madeAt: Self.now) == Self.now)
        #expect(VersionDating.deletion(covering: Self.at(-5), madeAt: Self.now) == Self.now)
        #expect(VersionDating.deletion(covering: Self.at(2), madeAt: Self.now) == Self.at(2))
    }

    @Test("Each key's versions are dated after the one before at that key, and another key's don't move them")
    func versionsOfEachKey() {
        var dates = VersionDates<String>()

        #expect(dates.version(at: "a", madeAt: Self.now) == Self.now)
        #expect(dates.version(at: "a", madeAt: Self.now) == Self.at(1))
        #expect(dates.version(at: "a", madeAt: Self.at(0.5)) == Self.at(2))
        #expect(dates.version(at: "b", madeAt: Self.now) == Self.now)
        #expect(dates.version(at: "a", madeAt: Self.at(10)) == Self.at(10))
    }

    @Test("A deletion is dated with the latest version at its keys, and a version after it a second on")
    func deletionThenVersion() {
        var dates = VersionDates<String>()
        _ = dates.version(at: "a", madeAt: Self.now)
        _ = dates.version(at: "a", madeAt: Self.now)

        #expect(dates.deletion(at: ["a", "b"], madeAt: Self.now) == Self.at(1))
        #expect(dates.version(at: "a", madeAt: Self.now) == Self.at(2))
        #expect(dates.version(at: "b", madeAt: Self.now) == Self.at(2))
        #expect(dates.deletion(at: [], madeAt: Self.now) == Self.now)
    }

    @Test("A write that went out later than it was dated, as mined, dates the next writes at its keys after it")
    func writeMovedOnDatesTheNext() {
        var dates = VersionDates<String>()
        _ = dates.version(at: "a", madeAt: Self.now)

        dates.record(Self.at(3), at: ["a"])
        #expect(dates.version(at: "a", madeAt: Self.now) == Self.at(4))

        dates.record(Self.at(5), at: ["a", "b"])
        #expect(dates.deletion(at: ["b"], madeAt: Self.now) == Self.at(5))
        #expect(dates.version(at: "b", madeAt: Self.now) == Self.at(6))
    }

    @Test("A write recorded as dated before the latest write at its key leaves that one the latest")
    func earlierRecordKeepsTheLatest() {
        var dates = VersionDates<String>()
        _ = dates.version(at: "a", madeAt: Self.at(2))

        dates.record(Self.now, at: ["a"])

        #expect(dates.version(at: "a", madeAt: Self.now) == Self.at(3))
    }

    @Test("Rounded down to whole seconds, as events carry dates, each version stays newer than the one before")
    func wholeSecondsStayInOrder() {
        var dates = VersionDates<String>()
        var seconds: [TimeInterval] = []
        for tenth in [0.1, 0.4, 0.4, 0.9, 1.2, 1.3] {
            let date = dates.version(at: "a", madeAt: Self.at(tenth))
            seconds.append(date.timeIntervalSince1970.rounded(.down))
        }

        #expect(seconds == seconds.sorted() && Set(seconds).count == seconds.count, "\(seconds)")
    }

    @Test("Dated so, each write at a key takes effect, however many come in one second and whatever their IDs")
    func writesTakeEffectInTheOrderMade() {
        var dates = VersionDates<String>()
        var latest = LatestVersions<Note>()

        // Each version has a higher ID than the one before, so a version dated as the one before would lose to it.
        for id in 1...3 {
            let note = Note("a", id: id, at: dates.version(at: "a", madeAt: Self.now).timeIntervalSince1970)
            _ = latest.apply(.version(note), at: Self.now)
            #expect(latest.version(for: "a")?.id == id)
        }

        let deletionDate = dates.deletion(at: ["a"], madeAt: Self.now)
        _ = latest.apply(.deletion(.init(keys: ["a"], by: "author", at: deletionDate)), at: Self.now)
        #expect(latest.version(for: "a") == nil)

        let back = Note("a", id: 4, at: dates.version(at: "a", madeAt: Self.now).timeIntervalSince1970)
        _ = latest.apply(.version(back), at: Self.now)
        #expect(latest.version(for: "a") == back)
    }
}
