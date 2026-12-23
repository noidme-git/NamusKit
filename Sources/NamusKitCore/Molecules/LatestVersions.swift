import Foundation

/// A thing that comes in versions, of which ``LatestVersions`` keeps the latest.
///
/// All of a key's versions come from one author: an address that names its author, say, or the version's own ID for a
/// thing that never changes. Two versions with one ID are the same version.
package protocol Versioned: Sendable {
    /// What a thing's versions share and replace each other under.
    associatedtype VersionKey: Hashable & Sendable

    /// What tells one version from every other, ordered so that of two versions with one date, the lower wins.
    associatedtype VersionID: Hashable & Comparable & Sendable

    /// Who made a version, and so who may delete it.
    associatedtype VersionAuthor: Hashable & Sendable

    /// The thing this is a version of.
    var versionKey: VersionKey { get }

    /// This version's own ID.
    var versionID: VersionID { get }

    /// Who made this version.
    var versionAuthor: VersionAuthor { get }

    /// When its author says this version was made.
    var versionDate: Date { get }

    /// When this version stops counting, if it ever does.
    var versionExpirationDate: Date? { get }
}

/// The latest version of each thing, from versions that arrive in any order, from any number of sources, any number of
/// times: Core's one owner of the rules for which version is current.
///
/// - The newest date wins, and of two versions with one date, the lower ID (NIP-01). A version older than the one
///   there changes nothing, now or when it arrives again.
/// - A version that's already there is ignored.
/// - Only a version's author can delete it. A deletion by ID removes that version and keeps it out for good; a
///   deletion by key removes the versions dated up to the deletion's date, the latest such date, and keeps them out,
///   while a newer version comes back. A deletion that arrives before its versions keeps them out all the same.
/// - A version or deletion dated further ahead of the moment it arrives than the policy's allowed clock skew is
///   ignored. A version that has expired when it arrives is ignored and kept out, and ``advance(to:)`` removes those
///   that expire while they're there.
/// - Up to the policy's tombstone capacity, the versions kept out, and separately the deletions by key, are
///   remembered, the oldest forgotten first. Past its capacity, if it has one, the oldest version goes; it's only out
///   of the window, so a replay of it may come back.
///
/// The order the updates arrive in doesn't change the outcome, as long as each thing's versions come from one author,
/// what's remembered stays within its capacity, and the versions stay within theirs.
///
/// It's a plain value: every date comes in with the update, so it reads no clock, and it logs nothing; the code that
/// applies the updates logs what changed.
package struct LatestVersions<Version: Versioned>: Sendable {
    /// How far ahead a date may be, and how much is kept.
    package struct Policy: Sendable, Hashable {
        /// The most versions kept, the newest; `nil` keeps every one.
        package var capacity: Int?

        /// How far past the moment an update arrives its date may be before it's ignored.
        package var allowedClockSkew: Duration

        /// The most versions kept out remembered, and separately the most deletions by key.
        package var tombstoneCapacity: Int

        /// Creates a policy; a capacity below zero counts as zero.
        ///
        /// - Parameters:
        ///   - capacity: The most versions kept, the newest; `nil`, the default, keeps every one.
        ///   - allowedClockSkew: How far ahead of its arrival an update may be dated; 15 minutes by default.
        ///   - tombstoneCapacity: The most versions kept out, and deletions by key, remembered; 4,096 by default.
        package init(capacity: Int? = nil, allowedClockSkew: Duration = .seconds(900), tombstoneCapacity: Int = 4_096) {
            self.capacity = capacity.map { max($0, 0) }
            self.allowedClockSkew = allowedClockSkew
            self.tombstoneCapacity = max(tombstoneCapacity, 0)
        }
    }

    /// Something that arrives about the things.
    package enum Update: Sendable {
        /// A version of a thing.
        case version(Version)

        /// Its author's deletion of versions.
        case deletion(Deletion)
    }

    /// An author's deletion of versions: by their IDs, and of things by their keys, up to the deletion's date.
    package struct Deletion: Sendable, Hashable {
        /// The versions it deletes.
        package var ids: Set<Version.VersionID>

        /// The things whose versions it deletes, those dated up to ``date``.
        package var keys: Set<Version.VersionKey>

        /// Who deletes them: it counts only for versions they made.
        package var author: Version.VersionAuthor

        /// When its author says they deleted them.
        package var date: Date

        /// Creates a deletion by `author` at `date`, of the versions `ids` names and the things `keys` names.
        package init(
            ids: Set<Version.VersionID> = [],
            keys: Set<Version.VersionKey> = [],
            by author: Version.VersionAuthor,
            at date: Date
        ) {
            self.ids = ids
            self.keys = keys
            self.author = author
            self.date = date
        }
    }

    /// What an update or the passing of time changed in ``versions``.
    package enum Change: Sendable {
        /// A thing's first version, or its first since its last one went.
        case added(Version)

        /// A newer version of a thing, in place of the one there.
        case replaced(old: Version, new: Version)

        /// A version that went, with nothing in its place.
        case removed(Version, Removal)
    }

    /// Why a version went.
    package enum Removal: Sendable, Hashable {
        /// Its author deleted it.
        case deleted

        /// It expired.
        case expired

        /// Newer versions of other things filled the capacity.
        case overCapacity
    }

    /// A version its author deleted by ID, or that expired: it stays out.
    private struct Tombstone: Hashable, Sendable {
        var id: Version.VersionID
        var author: Version.VersionAuthor
    }

    /// A thing its author deleted versions of.
    private struct DeletedKey: Hashable, Sendable {
        var key: Version.VersionKey
        var author: Version.VersionAuthor
    }

    /// The latest version of each thing, newest first, and equal dates by the lower ID.
    package private(set) var versions: [Version] = []

    /// The latest version of each thing, by its key.
    private var versionsByKey: [Version.VersionKey: Version] = [:]

    /// The key of each version there, by its ID.
    private var keysByID: [Version.VersionID: Version.VersionKey] = [:]

    /// The versions kept out, by their IDs and authors.
    private var tombstones: RecentRecords<Tombstone, Void>

    /// The latest date each author deleted each thing's versions up to.
    private var keyDeletions: RecentRecords<DeletedKey, Date>

    /// How far ahead a date may be, and how much is kept.
    private let policy: Policy

    /// Creates an empty set of versions.
    ///
    /// - Parameter policy: How far ahead a date may be, and how much is kept; by default every version is kept.
    package init(policy: Policy = Policy()) {
        self.policy = policy
        tombstones = RecentRecords(capacity: policy.tombstoneCapacity)
        keyDeletions = RecentRecords(capacity: policy.tombstoneCapacity)
    }

    /// When the first of the versions there expires, if any does.
    package var nextExpirationDate: Date? {
        versions.lazy.compactMap(\.versionExpirationDate).min()
    }

    /// The latest version of the thing `key` names, if there is one.
    package func version(for key: Version.VersionKey) -> Version? {
        versionsByKey[key]
    }

    /// Applies an update that arrived at `now`, and returns what it changed.
    package mutating func apply(_ update: Update, at now: Date) -> [Change] {
        switch update {
        case .version(let version):
            apply(version, at: now)
        case .deletion(let deletion):
            apply(deletion, at: now)
        }
    }

    /// Removes the versions expired by `now`, keeps them out, and returns what that changed.
    package mutating func advance(to now: Date) -> [Change] {
        let expired = versions.filter { Self.hasExpired($0, at: now) }
        for version in expired {
            remove(version)
            keepOut(version)
        }
        return expired.map { .removed($0, .expired) }
    }

    private mutating func apply(_ version: Version, at now: Date) -> [Change] {
        guard !isTooFarAhead(version.versionDate, of: now) else { return [] }
        guard !Self.hasExpired(version, at: now) else {
            keepOut(version)
            return []
        }
        guard keysByID[version.versionID] == nil, !isDeleted(version) else { return [] }
        guard let current = versionsByKey[version.versionKey] else {
            insert(version)
            guard let capacity = policy.capacity, versions.count > capacity, let oldest = versions.last else {
                return [.added(version)]
            }
            remove(oldest)
            return oldest.versionID == version.versionID ? [] : [.added(version), .removed(oldest, .overCapacity)]
        }
        guard Self.precedes(version, current) else { return [] }
        remove(current)
        insert(version)
        return [.replaced(old: current, new: version)]
    }

    private mutating func apply(_ deletion: Deletion, at now: Date) -> [Change] {
        guard !isTooFarAhead(deletion.date, of: now) else { return [] }
        var deleted: [Version.VersionKey: Version] = [:]
        for id in deletion.ids {
            tombstones.record((), for: Tombstone(id: id, author: deletion.author))
            if let key = keysByID[id], let version = versionsByKey[key], version.versionAuthor == deletion.author {
                deleted[key] = version
            }
        }
        for key in deletion.keys {
            let deletedKey = DeletedKey(key: key, author: deletion.author)
            if keyDeletions[deletedKey].map({ deletion.date > $0 }) ?? true {
                keyDeletions.record(deletion.date, for: deletedKey)
            }
            if let version = versionsByKey[key], version.versionAuthor == deletion.author,
                version.versionDate <= deletion.date {
                deleted[key] = version
            }
        }
        let removed = deleted.values.sorted(by: Self.precedes)
        removed.forEach { remove($0) }
        return removed.map { .removed($0, .deleted) }
    }

    /// Whether `date` is further ahead of `now` than the policy allows.
    private func isTooFarAhead(_ date: Date, of now: Date) -> Bool {
        date > now.addingTimeInterval(policy.allowedClockSkew.timeInterval)
    }

    /// Whether `version` has expired by `now`.
    private static func hasExpired(_ version: Version, at now: Date) -> Bool {
        version.versionExpirationDate.map { $0 <= now } ?? false
    }

    /// Keeps `version` out from now on.
    private mutating func keepOut(_ version: Version) {
        tombstones.record((), for: Tombstone(id: version.versionID, author: version.versionAuthor))
    }

    /// Whether `version`'s author deleted it, by its ID or its thing's key.
    private func isDeleted(_ version: Version) -> Bool {
        if tombstones[Tombstone(id: version.versionID, author: version.versionAuthor)] != nil { return true }
        let deleted = DeletedKey(key: version.versionKey, author: version.versionAuthor)
        return keyDeletions[deleted].map { version.versionDate <= $0 } ?? false
    }

    private mutating func insert(_ version: Version) {
        versions.insert(version, at: position(of: version))
        versionsByKey[version.versionKey] = version
        keysByID[version.versionID] = version.versionKey
    }

    private mutating func remove(_ version: Version) {
        versions.remove(at: position(of: version))
        versionsByKey[version.versionKey] = nil
        keysByID[version.versionID] = nil
    }

    /// Where `version` is, or would go, in ``versions``.
    private func position(of version: Version) -> Int {
        var low = 0
        var high = versions.count
        while low < high {
            let middle = (low + high) / 2
            if Self.precedes(versions[middle], version) {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low
    }

    /// Whether `version` wins over `other`, and so goes before it: it's newer, or as new with the lower ID.
    private static func precedes(_ version: Version, _ other: Version) -> Bool {
        guard version.versionDate == other.versionDate else { return version.versionDate > other.versionDate }
        return version.versionID < other.versionID
    }
}

extension LatestVersions.Change: Equatable where Version: Equatable {}

/// Records kept up to a capacity: past it, the one recorded longest ago is forgotten first.
private struct RecentRecords<Record: Hashable & Sendable, Value: Sendable>: Sendable {
    /// The most records kept.
    let capacity: Int

    /// The value of each record.
    private var values: [Record: Value] = [:]

    /// The records, the one recorded longest ago first.
    private var order: [Record] = []

    /// Creates an empty set of records that keeps up to `capacity`.
    init(capacity: Int) {
        self.capacity = capacity
    }

    /// The value recorded for `record`, if it's still kept.
    subscript(record: Record) -> Value? {
        values[record]
    }

    /// Records `value` for `record`, as the most recent, and forgets the oldest past the capacity.
    mutating func record(_ value: Value, for record: Record) {
        if values.updateValue(value, forKey: record) != nil {
            order.removeAll { $0 == record }
        }
        order.append(record)
        let excess = order.count - capacity
        guard excess > 0 else { return }
        for forgotten in order.prefix(excess) {
            values[forgotten] = nil
        }
        order.removeFirst(excess)
    }
}
