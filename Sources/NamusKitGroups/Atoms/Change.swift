import Foundation
import NamusKitIdentity

/// A change to a group that's in effect: what it did, who made it, and when.
///
/// Every change is a record its author signed. Members apply them in one order that every device computes the same way,
/// so all of them agree on the group. Show changes as the lines a conversation prints, such as "Ada added Grace".
public struct Change: Sendable, Hashable {
    /// What a change does, as a report shows it: every kind of change, the group's creation included.
    public enum Kind: Sendable, Hashable {
        /// Started the group with its name and first members, the creator first as an admin.
        case create(name: String, members: [Member])

        /// Added someone to the group, as a member or an admin.
        case add(PublicIdentity, role: Role)

        /// Took a member out of the group.
        case remove(Fingerprint)

        /// Made a member an admin, ranked below every admin there was.
        case promote(Fingerprint)

        /// Made an admin a member again.
        case demote(Fingerprint)

        /// Took its author out of the group.
        case leave

        /// Gave the group a new name.
        case rename(String)

        /// Started a new epoch: a new key for the group's messages, sealed to each member.
        case rotateKey
    }

    /// A change you make to a group you're in, with ``GroupStore/apply(_:to:)``: every kind of change but the group's
    /// creation, which ``GroupStore/create(named:members:)`` makes.
    public enum Edit: Sendable, Hashable {
        /// Adds someone to the group, as a member or an admin. Admins only.
        case add(PublicIdentity, role: Role = .member)

        /// Takes a member out of the group. Admins only, and an admin only takes out admins who rank below them.
        case remove(Fingerprint)

        /// Makes a member an admin, ranked below every admin there is. Admins only.
        case promote(Fingerprint)

        /// Makes an admin a member again. Admins only: an admin demotes the admins who rank below them, or themselves
        /// while another admin remains.
        case demote(Fingerprint)

        /// Takes you out of the group. When the last admin leaves, the member who joined first becomes one.
        case leave

        /// Gives the group a new name. Admins only.
        case rename(String)

        /// Starts a new epoch: a new key for the group's messages, sealed to each member. Any member may rotate the
        /// key; the store does it whenever who's in the group changes.
        case rotateKey
    }

    /// What the change does.
    public let kind: Kind

    /// The fingerprint of the member who made and signed it.
    public let author: Fingerprint

    /// When it was made, by its author's clock, to the millisecond.
    public let date: Date

    /// Creates a change, for example for a preview.
    public init(kind: Kind, author: Fingerprint, date: Date) {
        self.kind = kind
        self.author = author
        self.date = date
    }
}
