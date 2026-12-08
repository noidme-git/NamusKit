import Foundation
import NamusKitIdentity

/// A change to a group that's in effect: what it did, who made it, and when.
///
/// Every change is a record its author signed. Members apply them in one order that every device computes the same way,
/// so all of them agree on the group. Show changes as the lines a conversation prints, such as "Ada added Grace".
public struct Change: Sendable, Hashable {
    /// What a change does.
    public enum Kind: Sendable, Hashable {
        /// Starts the group with its name and first members, the creator first as an admin.
        ///
        /// Only ``GroupStore/create(named:members:)`` makes it; ``GroupStore/apply(_:to:)`` refuses it.
        case create(name: String, members: [Member])

        /// Adds someone to the group, as a member or an admin. Admins only.
        case add(PublicIdentity, role: Role = .member)

        /// Takes a member out of the group. Admins only, and an admin only takes out admins who rank below them.
        case remove(Fingerprint)

        /// Makes a member an admin, ranked below every admin there is. Admins only.
        case promote(Fingerprint)

        /// Makes an admin a member again. Admins only: an admin demotes the admins who rank below them, or themselves
        /// while another admin remains.
        case demote(Fingerprint)

        /// Takes its author out of the group. When the last admin leaves, the member who joined first becomes one.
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
