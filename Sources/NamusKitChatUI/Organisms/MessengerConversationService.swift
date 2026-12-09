import NamusKitMessaging

/// A conversation screen's service over NamusKitMessaging: history and changes from a `MessageStore`, and actions
/// through the `Messenger` that keeps it.
///
/// Give it the messenger and the store the messenger was made with, so the changes the messenger's actions make reach
/// the screen. Each call goes straight to theirs, which write what they do to their own logs, under "messaging" and
/// "messaging.store".
///
/// ```swift
/// let service = MessengerConversationService(messenger: messenger, store: store)
/// let model = ConversationModel(conversationID: chat.id, service: service, people: people, log: log)
/// ```
public struct MessengerConversationService: ConversationService {
    /// The messenger that sends, edits, deletes, reacts and marks read.
    private let messenger: Messenger
    /// The store the messenger keeps its conversations in.
    private let store: MessageStore

    /// Creates the service.
    ///
    /// - Parameters:
    ///   - messenger: The messenger that sends, edits, deletes, reacts and marks read.
    ///   - store: The store the messenger was made with.
    public init(messenger: Messenger, store: MessageStore) {
        self.messenger = messenger
        self.store = store
    }

    /// The conversation with `id` in the store, or nil.
    public func loadConversation(_ id: Conversation.ID) async throws -> Conversation? {
        try await store.loadConversation(id)
    }

    /// A page of the conversation's history from the store, oldest first.
    public func loadMessages(
        in conversationID: Conversation.ID,
        before message: Message.ID?,
        limit: Int
    ) async throws -> [Message] {
        try await store.loadMessages(in: conversationID, before: message, limit: limit)
    }

    /// The messages with these identifiers in the store, in history order.
    public func loadMessages(_ ids: [Message.ID]) async throws -> [Message] {
        try await store.loadMessages(ids)
    }

    /// How many messages from others in the conversation the store counts unread.
    public func unreadCount(in conversationID: Conversation.ID) async throws -> Int {
        try await store.unreadCount(in: conversationID)
    }

    /// The store's stream of the conversation's changes.
    public func updates(in conversationID: Conversation.ID) async -> AsyncStream<MessageStore.Change> {
        await store.updates(in: conversationID)
    }

    /// Sends a message through the messenger.
    @discardableResult
    public func send(
        _ body: Message.Body,
        in conversationID: Conversation.ID,
        inReplyTo: Message.ID?
    ) async throws -> Message {
        try await messenger.send(body, in: conversationID, inReplyTo: inReplyTo)
    }

    /// Sends a message again through the messenger.
    public func resend(_ id: Message.ID) async throws {
        try await messenger.resend(id)
    }

    /// Edits a message through the messenger.
    @discardableResult
    public func edit(_ id: Message.ID, text: String) async throws -> Message {
        try await messenger.edit(id, text: text)
    }

    /// Deletes a message for everyone through the messenger.
    @discardableResult
    public func delete(_ id: Message.ID) async throws -> Message {
        try await messenger.delete(id)
    }

    /// Removes a message from this device through the messenger, which takes it out of the outbox too.
    public func removeMessage(_ id: Message.ID) async throws {
        try await messenger.removeMessage(id)
    }

    /// Reacts to a message, or takes the reaction back, through the messenger.
    @discardableResult
    public func react(to id: Message.ID, with emoji: String?) async throws -> Message {
        try await messenger.react(to: id, with: emoji)
    }

    /// Marks messages read through the messenger, which sends read receipts as its receipt policy allows.
    @discardableResult
    public func markRead(in conversationID: Conversation.ID, through message: Message.ID) async throws -> [Message] {
        try await messenger.markRead(in: conversationID, through: message)
    }
}
