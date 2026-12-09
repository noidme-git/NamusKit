import NamusKitMessaging

/// An inbox's service over NamusKitMessaging: the list and its changes from a `MessageStore`, and actions through the
/// `Messenger` that keeps it when the app has one.
///
/// With a messenger, marking read sends read receipts as the messenger's `ReceiptPolicy` allows, and removing a
/// conversation also takes its undelivered messages out of the outbox. Without one, the store marks and removes, and
/// sends nothing. Each call goes straight to theirs, which write what they do to their own logs.
struct MessagingInboxService: InboxService {
    /// Where the conversations and their messages are kept.
    let store: MessageStore
    /// The messenger that sends from the store, if the app has one.
    let messenger: Messenger?

    func loadSummaries() async throws -> [ConversationSummary] {
        try await store.loadSummaries(includingArchived: true)
    }

    func summaryUpdates() async -> AsyncStream<[ConversationSummary]> {
        await store.summaryUpdates(includingArchived: true)
    }

    func loadConversation(_ id: Conversation.ID) async throws -> Conversation? {
        try await store.loadConversation(id)
    }

    func save(_ conversation: Conversation) async throws {
        try await store.save(conversation)
    }

    func loadMessages(in conversationID: Conversation.ID, limit: Int) async throws -> [Message] {
        try await store.loadMessages(in: conversationID, limit: limit)
    }

    func loadMessages(_ ids: Set<Message.ID>) async throws -> [Message] {
        try await store.loadMessages(ids)
    }

    func markRead(in conversationID: Conversation.ID, through message: Message.ID) async throws -> [Message] {
        if let messenger {
            return try await messenger.markRead(in: conversationID, through: message)
        }
        return try await store.markRead(in: conversationID, through: message)
    }

    func removeConversation(_ id: Conversation.ID) async throws {
        if let messenger {
            try await messenger.removeConversation(id)
        } else {
            try await store.removeConversation(id)
        }
    }
}
