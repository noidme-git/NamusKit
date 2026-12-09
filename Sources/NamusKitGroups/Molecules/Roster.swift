import Foundation
import NamusKitIdentity

/// A place in a group's history, for ranking members: the position of a record in the history's order, and an index
/// within a record that seats several members at once.
struct Rank: Sendable, Hashable, Comparable {
    /// The record's position in the history's order.
    let position: Int
    /// The member's index within the record.
    let index: Int

    /// Orders ranks by position, then index: the lower rank came first.
    static func < (lhs: Rank, rhs: Rank) -> Bool {
        (lhs.position, lhs.index) < (rhs.position, rhs.index)
    }
}

/// Where a member stands: their identity, when they last joined, and since when they've been an admin.
struct Seat: Sendable, Hashable {
    /// Their public identity.
    let identity: PublicIdentity
    /// When they last joined.
    let joined: Rank
    /// When they last became an admin; nil while they're a member.
    var adminSince: Rank?

    /// Their role.
    var role: Role {
        adminSince == nil ? .member : .admin
    }
}

/// A rotation that's in effect: the record that started an epoch.
struct Rotation: Sendable, Hashable {
    /// The rotation record.
    let id: RecordID
    /// The epoch it started.
    let epoch: UInt64
    /// Its position in the history's order.
    let position: Int
    /// When it was made, in milliseconds since 1970, by its author's clock.
    let milliseconds: Int64

    /// Whether it's newer than `other`: a higher epoch, or the same one later in the history's order.
    func isNewer(than other: Rotation) -> Bool {
        (epoch, position) > (other.epoch, other.position)
    }
}

/// Who's in a group, in which role, and the group's name: what the records in effect add up to.
///
/// A roster also holds the rules records follow, so the store checks a change before making it exactly as every device
/// checks the record once it arrives.
struct Roster: Sendable, Hashable {
    /// The group's name, cleaned.
    private(set) var name = ""
    /// Who created the group; nil until the creation is applied.
    private(set) var creator: Fingerprint?
    /// When the group was created, by its creator's clock, in milliseconds since 1970.
    private(set) var creationMilliseconds: Int64 = 0
    /// The members, by fingerprint.
    private(set) var seats: [Fingerprint: Seat] = [:]
    /// The newest rotation in effect: the current epoch.
    private(set) var currentRotation: Rotation?

    /// An empty roster, before a group's creation applies.
    init() {}

    /// A roster of `members`, who joined and became admins in the order listed, for a state an app makes itself.
    init(name: String, creator: Fingerprint, creationDate: Date, members: [Member]) {
        self.name = GroupName.clean(name)
        self.creator = creator
        let milliseconds = (creationDate.timeIntervalSince1970 * 1_000).rounded(.down)
        creationMilliseconds = milliseconds.isFinite ? Int64(exactly: milliseconds) ?? 0 : 0
        for (index, member) in members.enumerated() {
            let rank = Rank(position: 0, index: index)
            seats[member.id] = Seat(identity: member.identity, joined: rank, adminSince: member.isAdmin ? rank : nil)
        }
    }

    /// The members' fingerprints.
    var memberIDs: Set<Fingerprint> {
        Set(seats.keys)
    }

    /// The admin who ranks above every other: the one who became an admin first.
    var seniorAdmin: Fingerprint? {
        seats.compactMap { id, seat in seat.adminSince.map { (id, $0) } }.min { $0.1 < $1.1 }?.0
    }

    /// Whether the admin `author` ranks above the admin `target`: they became an admin first.
    private func outranks(_ author: Fingerprint, _ target: Fingerprint) -> Bool {
        guard let authorRank = seats[author]?.adminSince, let targetRank = seats[target]?.adminSince else {
            return false
        }
        return authorRank < targetRank
    }

    // MARK: Rules

    /// Checks that `author` may make a record of `body` now.
    ///
    /// - Throws: ``GroupsError/notAllowed`` when a creation comes after one, when the change takes an admin and
    ///   `author` isn't one, or when it names someone who outranks them or themselves where it can't;
    ///   ``GroupsError/notAMember`` when `author` isn't a member; and for the member a change names,
    ///   ``GroupsError/alreadyAMember``, ``GroupsError/memberNotFound``, ``GroupsError/roleUnchanged``,
    ///   ``GroupsError/lastAdmin`` or ``GroupsError/groupFull``.
    func check(_ body: Record.Body, by author: Fingerprint) throws(GroupsError) {
        if case .create(_, _, let members) = body {
            try checkCreation(of: members)
            return
        }
        guard creator != nil else { throw .notAllowed }
        guard let authorSeat = seats[author] else { throw .notAMember }
        guard !body.requiresAdmin || authorSeat.adminSince != nil else { throw .notAllowed }
        switch body {
        case .add(let identity, _):
            try checkAddition(of: identity)
        case .remove(let target):
            try checkRemoval(of: target, by: author)
        case .promote(let target):
            guard try seat(of: target).adminSince == nil else { throw .roleUnchanged }
        case .demote(let target):
            try checkDemotion(of: target, by: author)
        case .create, .leave, .rename, .rotateKey, .unknown:
            break
        }
    }

    /// Checks that a group with `members` can start here: none has started, and no two members share a signing key.
    private func checkCreation(of members: [Member]) throws(GroupsError) {
        guard creator == nil else { throw .notAllowed }
        guard Set(members.map(\.identity.verifyingKey)).count == members.count else { throw .alreadyAMember }
    }

    /// Checks that `identity` can join: they aren't a member, nobody shares their signing key, and there's room.
    private func checkAddition(of identity: PublicIdentity) throws(GroupsError) {
        guard seats[identity.fingerprint] == nil,
              !seats.values.contains(where: { $0.identity.verifyingKey == identity.verifyingKey }) else {
            throw .alreadyAMember
        }
        guard seats.count < GroupState.maximumMemberCount else { throw .groupFull }
    }

    /// Checks that the admin `author` may take `target` out: someone else, a member, or an admin they outrank.
    private func checkRemoval(of target: Fingerprint, by author: Fingerprint) throws(GroupsError) {
        guard target != author else { throw .notAllowed }
        guard try seat(of: target).adminSince == nil || outranks(author, target) else { throw .notAllowed }
    }

    /// Checks that the admin `author` may demote `target`: an admin they outrank, or themselves while another admin
    /// remains.
    private func checkDemotion(of target: Fingerprint, by author: Fingerprint) throws(GroupsError) {
        guard try seat(of: target).adminSince != nil else { throw .roleUnchanged }
        if target == author {
            guard seats.contains(where: { $0.key != author && $0.value.adminSince != nil }) else { throw .lastAdmin }
        } else {
            guard outranks(author, target) else { throw .notAllowed }
        }
    }

    /// The seat of `member`.
    private func seat(of member: Fingerprint) throws(GroupsError) -> Seat {
        guard let seat = seats[member] else { throw .memberNotFound }
        return seat
    }

    // MARK: Applying

    /// Applies `record`, which ``check(_:by:)`` allowed, at `position` in the history's order.
    mutating func apply(_ record: Record, at position: Int) {
        let rank = Rank(position: position, index: 0)
        switch record.body {
        case .create(_, let name, let members):
            seatFounders(members, of: record, at: position)
            self.name = GroupName.clean(name)
        case .add(let identity, let role):
            let adminSince = role == .admin ? rank : nil
            seats[identity.fingerprint] = Seat(identity: identity, joined: rank, adminSince: adminSince)
        case .remove(let target):
            seats[target] = nil
        case .promote(let target):
            seats[target]?.adminSince = rank
        case .demote(let target):
            seats[target]?.adminSince = nil
        case .leave:
            seats[record.author] = nil
            promoteFirstMemberIfNoAdminRemains(at: rank)
        case .rename(let name):
            self.name = GroupName.clean(name)
        case .rotateKey(let epoch, _):
            let rotation = Rotation(id: record.id, epoch: epoch, position: position, milliseconds: record.milliseconds)
            if currentRotation.map(rotation.isNewer(than:)) ?? true {
                currentRotation = rotation
            }
        case .unknown:
            break
        }
    }

    /// Seats a creation's members: the creator first, then the others in the order the record lists them.
    private mutating func seatFounders(_ members: [Member], of creation: Record, at position: Int) {
        creator = creation.author
        creationMilliseconds = creation.milliseconds
        let ordered = members.filter { $0.id == creation.author } + members.filter { $0.id != creation.author }
        for (index, member) in ordered.enumerated() {
            let rank = Rank(position: position, index: index)
            seats[member.id] = Seat(identity: member.identity, joined: rank, adminSince: member.isAdmin ? rank : nil)
        }
    }

    /// When the last admin has left, makes the member who joined first an admin at `rank`, so someone can still change
    /// the group.
    private mutating func promoteFirstMemberIfNoAdminRemains(at rank: Rank) {
        guard !seats.values.contains(where: { $0.adminSince != nil }),
              let first = seats.min(by: { $0.value.joined < $1.value.joined })?.key else { return }
        seats[first]?.adminSince = rank
    }
}

extension Record.Body {
    /// Whether only an admin may make a record of this kind.
    var requiresAdmin: Bool {
        switch self {
        case .add, .remove, .promote, .demote, .rename: true
        case .create, .leave, .rotateKey, .unknown: false
        }
    }
}

extension Record {
    /// Whose concurrent records this record cancels, when it takes someone out or takes their admin role: the member
    /// a removal or demotion names, or a leaver; and whether it cancels only their records that take an admin.
    var strongRemoval: (target: Fingerprint, adminRecordsOnly: Bool)? {
        switch body {
        case .remove(let target): (target, false)
        case .demote(let target): (target, true)
        case .leave: (author, false)
        default: nil
        }
    }
}
