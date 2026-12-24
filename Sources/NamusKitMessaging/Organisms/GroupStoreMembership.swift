import NamusKitGroups
import NamusKitIdentity

/// The membership of the groups a NamusKitGroups `GroupStore` holds, for a ``Messenger``.
///
/// A group's conversation is named by its `GroupID`, as ``Conversation/ID/init(group:)`` names it; a group named
/// any other way isn't held here. It logs nothing of its own: the store logs what it can't read.
///
/// ```swift
/// let messenger = Messenger(
///     identity: identity, store: messages, outbox: outbox, groups: GroupStoreMembership(store: groups)
/// )
/// try await messenger.send(Message.Body(text: "Hi all"), in: Conversation.ID(group: group.id))
/// ```
public struct GroupStoreMembership: GroupMembership {
    private let store: GroupStore

    /// Membership as `store` keeps it.
    public init(store: GroupStore) {
        self.store = store
    }

    /// The group's members, as the store holds them; nil for a group it doesn't hold.
    public func members(of group: String) async throws -> [PublicIdentity]? {
        guard let id = Conversation.ID.group(group).groupID else { return nil }
        return try await store.load(id)?.members.map(\.identity)
    }

    /// Whether the store's group takes in a message `sender` sends now, as `GroupStore.admitsMessage(from:in:)`
    /// decides: they're a member, or the store learned less than its former-member grace ago that they left.
    public func admitsMessage(from sender: Fingerprint, in group: String) async throws -> Bool {
        guard let id = Conversation.ID.group(group).groupID else { return false }
        return try await store.admitsMessage(from: sender, in: id)
    }

    /// The groups whose members change in the store from now on, a group it takes in or removes included. It
    /// finishes when the store goes.
    public func updates() async throws -> AsyncStream<Set<String>> {
        // The groups as they were before the store is followed: a change made while it starts is told all the same.
        let before = try await store.groups()
        let lists = try await store.updates()
        let (changes, continuation) = AsyncStream.makeStream(of: Set<String>.self)
        let task = Task {
            var known = Self.members(in: before)
            for await groups in lists {
                let current = Self.members(in: groups)
                let changed = Set(known.keys).union(current.keys).filter { known[$0] != current[$0] }
                if !changed.isEmpty {
                    continuation.yield(changed)
                }
                known = current
            }
            continuation.finish()
        }
        continuation.onTermination = { _ in task.cancel() }
        return changes
    }

    /// The members of each of `groups`, by the identifier that names it.
    private static func members(in groups: [GroupState]) -> [String: Set<Fingerprint>] {
        Dictionary(
            groups.map { ($0.id.hexEncodedString(), Set($0.members.map(\.id))) },
            uniquingKeysWith: { first, _ in first }
        )
    }
}
