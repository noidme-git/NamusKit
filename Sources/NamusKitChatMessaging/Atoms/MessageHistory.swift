import NamusKitMessaging

/// What a ``MessageIndexer`` reads, in NamusKitMessaging's own terms: every conversation, their messages a page at a
/// time, and each change from now on.
///
/// The app's `MessageStore` is the one the indexer's initialiser takes; its requirements are the store's, with the same
/// names and meanings. Tests give the indexer one that holds a read on command.
protocol MessageHistory: Sendable {
    /// Every conversation, archived ones too when `includingArchived`.
    func loadSummaries(includingArchived: Bool) async throws -> [ConversationSummary]

    /// A page of a conversation's messages, oldest first: the latest, or those just before `message`.
    func loadMessages(in conversationID: Conversation.ID, before message: Message.Key?, limit: Int) async throws
        -> [Message]

    /// A stream of every change from now on, in the order they happen.
    func updates() async -> AsyncStream<MessageStore.Change>
}
