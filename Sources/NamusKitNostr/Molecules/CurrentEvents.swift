import Foundation
import NamusKitCore

/// The latest version of each thing, from events that arrive in any order, from any number of relays, any number of
/// times: what a feed, a profile or a person's lists shows.
///
/// A replaceable or addressable event is a version of the thing at its ``Event/Address``: the newest wins, and of two
/// with one date, the one with the lower ID, first in the lexical order of its hex (NIP-01). Any other event is a
/// thing of its own, under its ``Event/ID``. An event that's already there changes nothing, and so does an older
/// version that arrives later. An event or a deletion dated more than 15 minutes ahead of its arrival is ignored.
///
/// A deletion (NIP-09, kind 5) is never one of the events: it takes down its author's own, through its
/// ``Event/deletionTargets``, and a deletion by anyone else takes nothing down. By ID, it takes that event down; by
/// address, the versions there dated up to the deletion's date, while a newer version comes back. What it took down
/// stays out when it arrives again, from another relay, say, and so does an event it names that arrives after it. A
/// thing whose latest version was deleted by ID has no version until a newer one arrives: an older copy stays out, as
/// a relay that replaced it would have it.
///
/// What it keeps out, it remembers up to a bound of each kind, the oldest forgotten first: 4,096 IDs deleted, 4,096
/// deletions by address, and 4,096 things whose latest version was deleted by ID or expired. Every ID a deletion names
/// counts, whoever sent it, as an ID doesn't say whose event it is until the event arrives. Past the bound, what was
/// forgotten may come in when it arrives again.
///
/// An event leaves at its ``Event/expirationDate`` (NIP-40): ``advance(to:)`` takes out those that have expired by
/// the moment it's given, so call it at ``nextExpirationDate``. An event that has expired when it arrives is ignored,
/// and one that expired stays out, as does an older version of its thing, until a newer one arrives.
///
/// ```swift
/// var current = CurrentEvents()
/// for event in arrived {
///     for change in current.apply(event, at: .now) {
///         show(change)
///     }
/// }
/// // Later, at current.nextExpirationDate:
/// for change in current.advance(to: .now) {
///     show(change)
/// }
/// ```
///
/// It's a plain value: every date comes in with the call, so it reads no clock, and it logs nothing; the code that
/// applies the events logs what changed. It keeps the latest version of every thing it's given, with no bound of its
/// own, for as long as the value lives: apply a bounded set, such as a page or what a filter's ``Filter/limit`` asks
/// for, or start a new value.
public struct CurrentEvents: Sendable {
    /// What an event changed in ``events``.
    public enum Change: Sendable, Equatable {
        /// A thing's first version, or its first since its last one went.
        case added(Event)

        /// A newer version of a thing, in place of the one with the ID `old`.
        case replaced(old: Event.ID, new: Event)

        /// The event with this ID went, with nothing in its place.
        case removed(Event.ID, Removal)
    }

    /// Why an event went.
    public enum Removal: Sendable, Hashable {
        /// Its author deleted it, or a newer version of its thing came in already deleted by ID and took it out.
        case deleted

        /// It expired, or a newer version of its thing came in already expired and took it out.
        case expired
    }

    /// The rules for which version is current: Core's, which keep every version.
    private var latest = LatestVersions<Version>()

    /// Creates an empty set of events.
    public init() {}

    /// The latest version of each thing, newest first, and of equal dates the lower ID first.
    public var events: [Event] {
        latest.versions.map(\.event)
    }

    /// When the first of the events there expires, if any does: when to call ``advance(to:)`` next.
    public var nextExpirationDate: Date? {
        latest.nextExpirationDate
    }

    /// The latest version of the thing at `address`, if there is one.
    public func event(at address: Event.Address) -> Event? {
        latest.version(for: .address(address))?.event
    }

    /// Applies an event that arrived at `now`, a deletion or a version of a thing, and returns what it changed.
    public mutating func apply(_ event: Event, at now: Date) -> [Change] {
        latest.apply(Self.update(for: event), at: now).compactMap(Change.init)
    }

    /// Takes out the events that have expired by `now`, and returns what that changed.
    public mutating func advance(to now: Date) -> [Change] {
        latest.advance(to: now).compactMap(Change.init)
    }

    /// What `event` says to Core's rules: a deletion of its author's events, or a version of a thing.
    private static func update(for event: Event) -> LatestVersions<Version>.Update {
        guard let targets = event.deletionTargets else { return .version(Version(event)) }
        return .deletion(LatestVersions.Deletion(
            ids: Set(targets.ids.map(OrderedID.init)),
            keys: Set(targets.addresses.map(Key.address)),
            by: event.author,
            at: event.createdAt
        ))
    }
}

extension CurrentEvents {
    /// What a thing's versions share: an address, which names its author, or an event's own ID.
    fileprivate enum Key: Hashable, Sendable {
        case address(Event.Address)
        case id(Event.ID)
    }

    /// An event's ID, ordered as NIP-01 breaks a tie: by its bytes, which is the lexical order of its hex.
    fileprivate struct OrderedID: Hashable, Comparable, Sendable {
        let id: Event.ID

        static func < (lhs: Self, rhs: Self) -> Bool {
            lhs.id.rawRepresentation.lexicographicallyPrecedes(rhs.id.rawRepresentation)
        }
    }

    /// An event as a version of the thing at its address, or of itself.
    fileprivate struct Version: Versioned {
        let event: Event
        let versionKey: Key
        let versionID: OrderedID
        let versionExpirationDate: Date?

        init(_ event: Event) {
            self.event = event
            versionKey = event.address.map(Key.address) ?? .id(event.id)
            versionID = OrderedID(id: event.id)
            versionExpirationDate = event.expirationDate
        }

        var versionAuthor: PublicKey { event.author }
        var versionDate: Date { event.createdAt }
    }
}

extension CurrentEvents.Change {
    /// The change Core's rules made, in events.
    fileprivate init?(_ change: LatestVersions<CurrentEvents.Version>.Change) {
        switch change {
        case .added(let version):
            self = .added(version.event)
        case .replaced(let old, let new):
            self = .replaced(old: old.event.id, new: new.event)
        case .removed(let version, .deleted):
            self = .removed(version.event.id, .deleted)
        case .removed(let version, .expired):
            self = .removed(version.event.id, .expired)
        case .removed(_, .overCapacity):
            // CurrentEvents keeps every version, so none goes over capacity.
            return nil
        }
    }
}
