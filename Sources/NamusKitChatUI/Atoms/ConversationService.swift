import NamusKitMessaging

/// What a conversation screen reads and does: its history, a stream of its changes, and the actions people take on
/// its messages, in NamusKitMessaging's own terms.
///
/// ``MessengerConversationService`` is the one an app uses, over NamusKitMessaging's `Messenger` and `MessageStore`;
/// its requirements are theirs, with the same names and meanings. Implement it yourself to show a conversation kept
/// somewhere else, such as a seller chat on a server, or to script one for tests and previews.
///
/// A ``ConversationModel`` shows what ``updates(in:)`` reports, not what its actions return, so the stream must report
/// every change to the conversation in the order it happened, those its own actions make included, as
/// `MessageStore.updates(in:)` does.
public protocol ConversationService: Sendable {
    /// The conversation with `id`, or nil when there's none.
    func loadConversation(_ id: Conversation.ID) async throws -> Conversation?

    /// A page of a conversation's history, oldest first: the latest messages, or those just before `message`.
    ///
    /// - Throws: `MessagingError.messageNotFound` when `message` isn't in the conversation.
    func loadMessages(in conversationID: Conversation.ID, before message: Message.ID?, limit: Int) async throws
        -> [Message]

    /// The messages with these identifiers, in any conversation, in history order: for the messages replies quote.
    func loadMessages(_ ids: [Message.ID]) async throws -> [Message]

    /// How many messages from others in the conversation haven't been read, not counting deleted ones.
    func unreadCount(in conversationID: Conversation.ID) async throws -> Int

    /// A stream of the changes to one conversation from now on, in the order they happen: its messages saved and
    /// removed, the conversation saved and removed, and everything removed.
    func updates(in conversationID: Conversation.ID) async -> AsyncStream<MessageStore.Change>

    /// Sends a message to everyone in a conversation, replying to `inReplyTo` if it isn't nil.
    ///
    /// - Returns: The message as stored.
    @discardableResult
    func send(_ body: Message.Body, in conversationID: Conversation.ID, inReplyTo: Message.ID?) async throws
        -> Message

    /// Sends a message again to the participants it failed to reach.
    func resend(_ id: Message.ID) async throws

    /// Changes the words of a message the person sent, for everyone.
    ///
    /// - Returns: The message as stored.
    @discardableResult
    func edit(_ id: Message.ID, text: String) async throws -> Message

    /// Deletes a message the person sent, for everyone.
    ///
    /// - Returns: The message as stored.
    @discardableResult
    func delete(_ id: Message.ID) async throws -> Message

    /// Removes a message from this device alone.
    func removeMessage(_ id: Message.ID) async throws

    /// Sets the person's reaction to a message, or takes it back for nil.
    ///
    /// - Returns: The message as stored.
    @discardableResult
    func react(to id: Message.ID, with emoji: String?) async throws -> Message

    /// Marks the messages from others read, up to and including `message`, and sends read receipts as the app's
    /// policy allows.
    ///
    /// - Returns: The messages this marked read.
    @discardableResult
    func markRead(in conversationID: Conversation.ID, through message: Message.ID) async throws -> [Message]
}
