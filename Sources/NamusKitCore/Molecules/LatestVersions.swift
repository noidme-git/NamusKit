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
///
/// It's a plain value: every date comes in with the update, so it reads no clock, and it logs nothing; the code that
/// applies the updates logs what changed.
package struct LatestVersions<Version: Versioned>: Sendable {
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
    private var tombstones: Set<Tombstone> = []

    /// The latest date each author deleted each thing's versions up to.
    private var keyDeletions: [DeletedKey: Date] = [:]

    /// Creates an empty set of versions.
    package init() {}

    /// The latest version of the thing `key` names, if there is one.
    package func version(for key: Version.VersionKey) -> Version? {
        versionsByKey[key]
    }

    /// Applies an update that arrived at `now`, and returns what it changed.
    package mutating func apply(_ update: Update, at now: Date) -> [Change] {
        switch update {
        case .version(let version):
            apply(version)
        case .deletion(let deletion):
            apply(deletion)
        }
    }

    private mutating func apply(_ version: Version) -> [Change] {
        guard keysByID[version.versionID] == nil, !isDeleted(version) else { return [] }
        guard let current = versionsByKey[version.versionKey] else {
            insert(version)
            return [.added(version)]
        }
        guard Self.precedes(version, current) else { return [] }
        remove(current)
        insert(version)
        return [.replaced(old: current, new: version)]
    }

    private mutating func apply(_ deletion: Deletion) -> [Change] {
        for id in deletion.ids {
            tombstones.insert(Tombstone(id: id, author: deletion.author))
        }
        for key in deletion.keys {
            let deleted = DeletedKey(key: key, author: deletion.author)
            if keyDeletions[deleted].map({ deletion.date > $0 }) ?? true {
                keyDeletions[deleted] = deletion.date
            }
        }
        let byID = deletion.ids.compactMap { keysByID[$0] }.compactMap { versionsByKey[$0] }
        let byKey = deletion.keys.compactMap { versionsByKey[$0] }
        let removed = (byID + byKey)
            .filter(isDeleted)
            .reduce(into: [Version.VersionID: Version]()) { $0[$1.versionID] = $1 }
            .values
            .sorted(by: Self.precedes)
        removed.forEach { remove($0) }
        return removed.map { .removed($0, .deleted) }
    }

    /// Whether `version`'s author deleted it, by its ID or its thing's key.
    private func isDeleted(_ version: Version) -> Bool {
        if tombstones.contains(Tombstone(id: version.versionID, author: version.versionAuthor)) { return true }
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
