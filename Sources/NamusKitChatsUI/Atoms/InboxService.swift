import NamusKitMessaging

/// What an ``InboxModel`` reads from and does to the conversations it lists, in NamusKitMessaging's own terms.
///
/// ``MessagingInboxService`` is the one the model's initialiser makes, over the app's `MessageStore` and, when it has
/// one, its `Messenger`; its requirements are theirs, with the same names and meanings. Tests give the model one that
/// fails or waits on command.
protocol InboxService: Sendable {
    /// Every conversation, archived ones too, the most recently active first.
    func loadSummaries() async throws -> [ConversationSummary]

    /// A stream of the list of conversations, archived ones too: now, and again after changes.
    func summaryUpdates() async -> AsyncStream<[ConversationSummary]>

    /// The conversation with `id`, or nil when there's none.
    func loadConversation(_ id: Conversation.ID) async throws -> Conversation?

    /// Saves changes to a conversation, such as its flags.
    func save(_ conversation: Conversation) async throws

    /// A conversation's latest messages, oldest first.
    func loadMessages(in conversationID: Conversation.ID, limit: Int) async throws -> [Message]

    /// The messages with these identifiers, in any conversation, in history order: for the messages replies quote.
    func loadMessages(_ ids: Set<Message.ID>) async throws -> [Message]

    /// Marks the messages from others read, up to and including `message`, and sends read receipts as the app's
    /// policy allows when the service sends at all.
    ///
    /// - Returns: The messages this marked read.
    func markRead(in conversationID: Conversation.ID, through message: Message.ID) async throws -> [Message]

    /// Removes a conversation and its messages from this device.
    func removeConversation(_ id: Conversation.ID) async throws
}
