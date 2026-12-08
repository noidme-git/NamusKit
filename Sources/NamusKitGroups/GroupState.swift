import Foundation
import NamusKitIdentity

/// A group as its members' records add up to: its name, who's in it, and the current epoch.
///
/// Every member's device computes the same state from the same records, whatever order they arrived in. A state is a
/// value: ask the ``GroupStore`` again, or follow ``GroupStore/updates()``, to see changes.
public struct GroupState: Sendable, Hashable, Identifiable {
    /// The most members a group may have.
    public static let maximumMemberCount = 1_000

    /// The most characters a group's name keeps. Longer names are cut, never inside a character.
    public static let maximumNameLength = 100

    /// The group's identifier.
    public let id: GroupID

    /// The group's name, cleaned so it can't hide, reorder or flood the text around it: no invisible or direction
    /// characters, one space for any run of whitespace, at most ``maximumNameLength`` characters. It can be empty.
    public let name: String

    /// The members, in the order they joined; the creator first while they're in it.
    public let members: [Member]

    /// The fingerprint of the member who created the group, who may have left it since.
    public let creator: Fingerprint

    /// When the group was created, by its creator's clock.
    public let creationDate: Date

    /// The current epoch: the number of the group's key that seals new messages. It grows each time the key rotates.
    public let epoch: UInt64

    /// The roster the state shows, for the rules ``allows(_:by:)`` applies.
    let roster: Roster

    /// Creates a state, for example for a preview: `members` joined in the order listed, and its admins became admins
    /// in that order too, so the first ranks highest. The name is cleaned.
    public init(
        id: GroupID,
        name: String,
        members: [Member],
        creator: Fingerprint,
        creationDate: Date = Date(timeIntervalSince1970: 0),
        epoch: UInt64 = 1
    ) {
        let roster = Roster(name: name, creator: creator, creationDate: creationDate, members: members)
        self.init(id: id, roster: roster, epoch: epoch)
    }

    /// The state of the group `id` with `roster`, whose creation is applied, at `epoch` or the epoch of the roster's
    /// current rotation.
    init(id: GroupID, roster: Roster, epoch: UInt64? = nil) {
        self.id = id
        self.roster = roster
        name = roster.name
        members = roster.seats
            .sorted { $0.value.joined < $1.value.joined }
            .map { Member(identity: $0.value.identity, role: $0.value.role) }
        creator = roster.creator ?? Self.unknownCreator
        creationDate = Date(timeIntervalSince1970: TimeInterval(roster.creationMilliseconds) / 1_000)
        self.epoch = epoch ?? roster.currentRotation?.epoch ?? 0
    }

    /// The member with `id`, or nil when they aren't in the group.
    public func member(_ id: Fingerprint) -> Member? {
        roster.seats[id].map { Member(identity: $0.identity, role: $0.role) }
    }

    /// Whether the group's rules let `author` make `change` now: for example, whether to show a button that removes a
    /// member.
    ///
    /// The rules are the ones every member's device applies to the change's record. Creating a group is never allowed
    /// here: it's not a change to an existing group.
    public func allows(_ change: Change.Kind, by author: Fingerprint) -> Bool {
        guard let body = Record.Body(change) else { return false }
        return (try? roster.check(body, by: author)) != nil
    }

    /// Stands in for a creator before a creation is applied, which a state never shows.
    private static let unknownCreator: Fingerprint = {
        guard let fingerprint = try? Fingerprint(rawRepresentation: Data(count: 32)) else {
            preconditionFailure("32 bytes make a fingerprint")
        }
        return fingerprint
    }()
}

extension Record.Body {
    /// The body of a record that makes `change`, with its name cleaned; nil for a creation, which only the store makes.
    init?(_ change: Change.Kind) {
        switch change {
        case .create: return nil
        case .add(let identity, let role): self = .add(identity, role)
        case .remove(let target): self = .remove(target)
        case .promote(let target): self = .promote(target)
        case .demote(let target): self = .demote(target)
        case .leave: self = .leave
        case .rename(let name): self = .rename(GroupName.clean(name))
        case .rotateKey: self = .rotateKey(epoch: 1, commitment: Data(count: KeyCommitment.byteCount))
        }
    }
}
