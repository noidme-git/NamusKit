import Foundation

/// How a writer dates the versions and deletions it makes of a thing, so each takes effect after the writes it made
/// before, however soon it follows them: Core's one owner of those dates, as ``LatestVersions`` is of which version is
/// current.
///
/// - **A new version** is dated when it's made, or a second after the latest write at its key when it's made less than
///   a second after that write, or before it. Of two versions with one date the lower ID wins (NIP-01), which may be
///   the older one, and a deletion by key takes the versions dated up to it, so a version dated with the write before
///   it, or earlier, would be lost. The step is a second because events carry whole seconds: rounded down, a version
///   dated a second on is still newer.
/// - **A deletion by key** is dated when it's made, or with the latest version at its key when that's later, so it
///   takes every version made there before it.
///
/// ``VersionDates`` keeps the latest date a writer gave each key, and dates its next write there. Pure value code: it
/// reads no clock and logs nothing.
package enum VersionDating {
    /// The date of a new version made at `now` of a thing whose latest write, a version or a deletion, is dated
    /// `latest`: `now`, or a second after `latest` when `now` isn't that far past it; `now` when there's none.
    package static func version(after latest: Date?, madeAt now: Date) -> Date {
        guard let latest else { return now }
        return max(now, latest.addingTimeInterval(1))
    }

    /// The date of a deletion made at `now` of a thing's versions, whose latest write is dated `latest`: `now`, or
    /// `latest` when that's later, so the deletion takes every version made before it; `now` when there's none.
    package static func deletion(covering latest: Date?, madeAt now: Date) -> Date {
        guard let latest else { return now }
        return max(now, latest)
    }
}

/// The latest date one writer gave its writes at each key, which dates its next write there by ``VersionDating``'s
/// rules: give each writer its own, and date every write it makes at a key through it. A write whose date moves on
/// after it's dated, as proof of work moves an event's date by the time mining takes, is recorded with the date it
/// goes out with, so the next write there is dated after that one.
package struct VersionDates<Key: Hashable & Sendable>: Sendable {
    /// The date of the latest write at each key.
    private var latest: [Key: Date] = [:]

    /// Creates the dates of a writer that has made no writes.
    package init() {}

    /// The date of a new version of the thing at `key` made at `now`, which is then its latest write.
    package mutating func version(at key: Key, madeAt now: Date) -> Date {
        let date = VersionDating.version(after: latest[key], madeAt: now)
        latest[key] = date
        return date
    }

    /// The date of a deletion of the things at `keys` made at `now`, which is then the latest write at each of them:
    /// `now`, or the latest write at any of them when that's later.
    package mutating func deletion(at keys: some Sequence<Key>, madeAt now: Date) -> Date {
        let keys = Array(keys)
        let date = VersionDating.deletion(covering: keys.compactMap { latest[$0] }.max(), madeAt: now)
        for key in keys {
            latest[key] = date
        }
        return date
    }

    /// Records a write at `keys` that goes out dated `date`, later than it was dated here, as once it's mined: `date`
    /// is then the latest write at each of them, unless one there is later.
    package mutating func record(_ date: Date, at keys: some Sequence<Key>) {
        for key in keys {
            latest[key] = max(latest[key] ?? date, date)
        }
    }
}
