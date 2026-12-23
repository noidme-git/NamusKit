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
///
/// It's a plain value: every date comes in with the update, so it reads no clock, and it logs nothing; the code that
/// applies the updates logs what changed.
package struct LatestVersions<Version: Versioned>: Sendable {
    /// Something that arrives about the things.
    package enum Update: Sendable {
        /// A version of a thing.
        case version(Version)
    }

    /// What an update or the passing of time changed in ``versions``.
    package enum Change: Sendable {
        /// A thing's first version, or its first since its last one went.
        case added(Version)

        /// A newer version of a thing, in place of the one there.
        case replaced(old: Version, new: Version)
    }

    /// The latest version of each thing, newest first, and equal dates by the lower ID.
    package private(set) var versions: [Version] = []

    /// The latest version of each thing, by its key.
    private var versionsByKey: [Version.VersionKey: Version] = [:]

    /// The key of each version there, by its ID.
    private var keysByID: [Version.VersionID: Version.VersionKey] = [:]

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
        }
    }

    private mutating func apply(_ version: Version) -> [Change] {
        guard keysByID[version.versionID] == nil else { return [] }
        guard let current = versionsByKey[version.versionKey] else {
            insert(version)
            return [.added(version)]
        }
        guard Self.precedes(version, current) else { return [] }
        remove(current)
        insert(version)
        return [.replaced(old: current, new: version)]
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
