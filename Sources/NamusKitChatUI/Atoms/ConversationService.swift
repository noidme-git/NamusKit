/// What a conversation screen reads and does, in the app's own identifiers: a conversation's history, a stream of its
/// changes, and the actions people take on its messages.
///
/// Implement it over wherever the app keeps its conversations: a messaging kit on the device, a server of its own, or a
/// script for tests and previews. Each message is a ``MessageRecord`` named by its ``MessageRecord/Key``, and every
/// action on one takes its key, so a message another author sent with the same identifier is never acted on in its
/// place.
///
/// A ``ConversationModel`` shows what ``updates(in:)`` reports, not what its actions return, so the stream must report
/// every change to the conversation in the order it happened, those its own actions make included. What a call throws
/// reaches the screen as it is, in ``ConversationFailure/error``.
public protocol ConversationService: Sendable {
    /// The conversation with `id`, or nil when there's none.
    func loadConversation(_ id: ConversationRecord.ID) async throws -> ConversationRecord?

    /// A page of a conversation's history, in history order: its latest messages, or those just before `message`.
    ///
    /// - Throws: An error of the service's own when `message` isn't in the conversation.
    func loadMessages(in conversationID: ConversationRecord.ID, before message: MessageRecord.Key?, limit: Int)
        async throws -> [MessageRecord]

    /// The messages of a conversation with these identifiers, whoever wrote them, in history order: for the messages
    /// replies quote, which name them by identifier alone.
    func loadMessages(_ ids: [MessageRecord.ID], in conversationID: ConversationRecord.ID) async throws
        -> [MessageRecord]

    /// How many messages from others in the conversation haven't been read, not counting deleted ones.
    func unreadCount(in conversationID: ConversationRecord.ID) async throws -> Int

    /// A stream of the changes to one conversation from now on, in the order they happen.
    func updates(in conversationID: ConversationRecord.ID) async -> AsyncStream<ConversationRecord.Change>

    /// Sends a message to everyone in a conversation, replying to the message with identifier `inReplyTo` if it isn't
    /// nil.
    ///
    /// - Returns: The message as kept.
    @discardableResult
    func send(_ body: MessageRecord.Body, in conversationID: ConversationRecord.ID, inReplyTo: MessageRecord.ID?)
        async throws -> MessageRecord

    /// Sends a message again to those it failed to reach.
    func resend(_ message: MessageRecord.Key) async throws

    /// Changes the words of a message the person sent, for everyone.
    ///
    /// - Returns: The message as kept.
    @discardableResult
    func edit(_ message: MessageRecord.Key, text: String) async throws -> MessageRecord

    /// Deletes a message the person sent, for everyone.
    ///
    /// - Returns: The message as kept.
    @discardableResult
    func delete(_ message: MessageRecord.Key) async throws -> MessageRecord

    /// Removes a message from this device alone.
    func removeMessage(_ message: MessageRecord.Key) async throws

    /// Sets the person's reaction to a message, or takes it back for nil.
    ///
    /// - Returns: The message as kept.
    @discardableResult
    func react(to message: MessageRecord.Key, with emoji: String?) async throws -> MessageRecord

    /// Marks the messages from others in the message's conversation read, up to and including it, and sends read
    /// receipts as the app's policy allows.
    ///
    /// - Returns: The messages this marked read.
    @discardableResult
    func markRead(through message: MessageRecord.Key) async throws -> [MessageRecord]
}
