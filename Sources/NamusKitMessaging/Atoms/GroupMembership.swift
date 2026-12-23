import NamusKitIdentity

/// Who is in each group, as the app's one owner of group membership keeps it: a ``Messenger`` seals a group's messages
/// to its members, and takes in what a member sends, by it.
///
/// A group is named by the identifier its conversation's ``Conversation/ID/group(_:)`` holds. ``GroupStoreMembership``
/// reads membership from NamusKitGroups' `GroupStore`; an app that keeps its groups some other way conforms its own.
public protocol GroupMembership: Sendable {
    /// The group's members, this device's own identity among them while it's a member; nil for a group not held here.
    func members(of group: String) async throws -> [PublicIdentity]?

    /// Whether the group takes in a message `sender` sends now: they're a member, or they left or were taken out so
    /// lately that what they sent before may still be on its way. False for a group not held here.
    func admitsMessage(from sender: Fingerprint, in group: String) async throws -> Bool

    /// The groups whose members change, from now on, by the identifiers that name them: a group that's added or
    /// removed included. It finishes when whatever keeps the groups goes.
    func updates() async throws -> AsyncStream<Set<String>>
}
