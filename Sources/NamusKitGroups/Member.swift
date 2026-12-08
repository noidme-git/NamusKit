import Foundation
import NamusKitIdentity

/// What a member may do in a group.
///
/// Every member can send messages, rotate the group's key and leave. Admins also add and remove members, promote and
/// demote admins, and rename the group. Admins rank by when they became admins: an admin removes or demotes only the
/// admins who became admins after them, so two admins can never remove each other, and while the creator stays an
/// admin, nobody can remove or demote them. Its `Codable` form is its raw value, `"member"` or `"admin"`.
public enum Role: String, Sendable, Hashable, CaseIterable, Codable {
    /// A member who sends and reads messages.
    case member

    /// A member who also changes who's in the group, who's an admin, and the group's name.
    case admin
}

/// Someone in a group: their public identity and their role.
public struct Member: Sendable, Hashable, Identifiable {
    /// Their public identity: it checks their signatures, and the group's keys are sealed to it.
    public let identity: PublicIdentity

    /// What they may do in the group.
    public let role: Role

    /// The fingerprint of their public identity, which tells members apart.
    public let id: Fingerprint

    /// Creates a member.
    public init(identity: PublicIdentity, role: Role = .member) {
        self.identity = identity
        self.role = role
        id = identity.fingerprint
    }

    /// Whether they're an admin.
    public var isAdmin: Bool {
        role == .admin
    }
}

extension Member: Codable {
    private enum CodingKeys: String, CodingKey {
        case identity
        case role
    }

    /// Decodes a member from their public identity and role.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            identity: container.decode(PublicIdentity.self, forKey: .identity),
            role: container.decode(Role.self, forKey: .role)
        )
    }

    /// Encodes the member's public identity and role.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(identity, forKey: .identity)
        try container.encode(role, forKey: .role)
    }
}
