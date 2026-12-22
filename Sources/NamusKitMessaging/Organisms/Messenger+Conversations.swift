import Foundation
import NamusKitIdentity

extension Messenger {
    /// The conversation an event from `sender` belongs in: the one with them, or the group it names, which must hold
    /// this device and admit them.
    ///
    /// - Throws: ``WaitingForGroup`` when the membership doesn't hold the group, or doesn't admit the sender to it;
    ///   ``TurnedDown`` when this device isn't a member, or the messenger takes part in no group.
    func admittedConversationID(
        for event: Event,
        from sender: PublicIdentity
    ) async throws -> Conversation.ID {
        guard let group = event.group else { return .direct(sender.fingerprint) }
        guard let groups else { throw TurnedDown(reason: "this messenger takes part in no group") }
        guard let members = try await groups.members(of: group) else { throw WaitingForGroup() }
        guard members.contains(where: { $0.fingerprint == identity.fingerprint }) else {
            throw TurnedDown(reason: "not a member here")
        }
        guard try await groups.admitsMessage(from: sender.fingerprint, in: group) else { throw WaitingForGroup() }
        return .group(group)
    }

    /// Adds the conversation with `conversationID` to the store when it isn't there yet: the one with `sender`, as a
    /// request when `decision` holds them as one, or the group's.
    func addConversation(
        _ conversationID: Conversation.ID,
        with sender: PublicIdentity,
        decision: SenderDecision
    ) async throws {
        switch conversationID {
        case .direct:
            let conversation = Conversation(with: sender, isRequest: decision == .holdAsRequest)
            let (_, isNew) = try await store.loadOrAdd(conversation)
            if isNew {
                log.info("""
                    \(redacted: sender.fingerprint) started a conversation, as a request \(conversation.isRequest)
                    """)
            }
        case .group(let group):
            try await addGroupConversation(group)
        }
    }

    /// Adds the conversation of `group` to the store when it isn't there yet: the membership holds the group, so its
    /// first message, sent or received, starts it.
    func addGroupConversation(_ group: String) async throws {
        let (_, isNew) = try await store.loadOrAdd(Conversation(group: group))
        if isNew {
            log.info("Started the conversation of group \(redacted: group)")
        }
    }
}

/// An event names a group the membership doesn't hold, or doesn't admit its sender to: it waits for the group.
struct WaitingForGroup: Error {}

/// An event names a group this device has no part in: it's turned down, unanswered.
struct TurnedDown: Error {
    /// Why, for the log.
    let reason: String
}
