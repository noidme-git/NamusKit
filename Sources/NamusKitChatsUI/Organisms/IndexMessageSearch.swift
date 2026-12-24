import NamusKitChatUI
import NamusKitSearch

/// Finds messages in a NamusKitSearch index that holds their ``MessageDocument``s, newest first.
///
/// The index writes what it does to its own log. A result that isn't a message's document is left out.
///
/// ```swift
/// let inbox = InboxModel(
///     service: service,
///     directory: directory,
///     search: IndexMessageSearch(index: searchIndex),
///     files: files
/// )
/// ```
public struct IndexMessageSearch: MessageSearch {
    /// The index the app's indexer keeps.
    public let index: SearchIndex

    /// Creates a search of `index`.
    public init(index: SearchIndex) {
        self.index = index
    }

    /// The messages in `conversations`, or in every conversation, whose words or files' names match `query`, newest
    /// first.
    public func messages(
        matching query: SearchQuery,
        in conversations: Set<ConversationRecord.ID>?,
        limit: Int
    ) async throws -> [MessageSearchResult] {
        let messages = SearchQuery(
            query.text,
            filter: MessageDocument.filter(in: conversations),
            order: .newestFirst,
            snippetLength: query.snippetLength
        )
        return try await index.results(for: messages, limit: limit).compactMap { result in
            MessageDocument.key(of: result).map { key in
                MessageSearchResult(key: key, snippet: result.snippet, date: result.date)
            }
        }
    }
}
