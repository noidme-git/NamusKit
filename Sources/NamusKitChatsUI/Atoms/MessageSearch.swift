import NamusKitChatUI
import NamusKitSearch

/// Where an ``InboxModel`` finds messages by their words, in the app's own identifiers.
///
/// ``IndexMessageSearch`` finds them in a NamusKitSearch index that holds ``MessageDocument``s; an app whose server
/// searches gives the model one of its own.
///
/// ```swift
/// struct ServerSearch: MessageSearch {
///     let api: ChatAPI
///
///     func messages(matching query: SearchQuery, in conversations: Set<ConversationRecord.ID>?, limit: Int)
///         async throws -> [MessageSearchResult] {
///         try await api.search(query.text, in: conversations, limit: limit)
///     }
/// }
/// ```
public protocol MessageSearch: Sendable {
    /// The messages whose words match `query`, newest first, at most `limit` of them.
    ///
    /// - Parameters:
    ///   - query: What the person typed, as a query.
    ///   - conversations: The conversations to search, or nil for every one.
    ///   - limit: The most messages to give.
    /// - Throws: An error of the search's own when it can't search, or `CancellationError` (or NamusKitSearch's
    ///   `SearchError.cancelled`) once the task that asked is cancelled.
    func messages(matching query: SearchQuery, in conversations: Set<ConversationRecord.ID>?, limit: Int)
        async throws -> [MessageSearchResult]
}
