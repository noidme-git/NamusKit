import Foundation
import NamusKitChatUI
import NamusKitSearch

/// What an inbox found for what the person typed: conversations whose names match, then messages whose words do.
///
/// The parts that match are marked in NamusKitSearch's ``NamusKitSearch/HighlightedText``, by character offsets, so
/// a view shows them its own way. Archived conversations are found too; requests aren't.
///
/// ```swift
/// ForEach(inbox.searchResults.conversations) { match in
///     Text(match.title.attributedString(highlightedWith: bold))
/// }
/// ```
public struct InboxSearchResults: Sendable, Equatable {
    /// The conversations whose names match, in the order the inbox lists them.
    public var conversations: [ConversationMatch]
    /// The messages whose words match, newest first.
    public var messages: [MessageMatch]

    /// Creates results; none by default.
    ///
    /// - Parameters:
    ///   - conversations: The conversations whose names match.
    ///   - messages: The messages whose words match.
    public init(conversations: [ConversationMatch] = [], messages: [MessageMatch] = []) {
        self.conversations = conversations
        self.messages = messages
    }

    /// Whether nothing was found.
    public var isEmpty: Bool {
        conversations.isEmpty && messages.isEmpty
    }

    /// Shows `row` in place of the row with its ID, in every match of its conversation, as after its presence or
    /// draft changed, which changes no match.
    mutating func replaceRow(_ row: InboxRow) {
        for index in conversations.indices where conversations[index].row.id == row.id {
            conversations[index].row = row
        }
        for index in messages.indices where messages[index].row.id == row.id {
            messages[index].row = row
        }
    }
}

/// A conversation whose name matches a search.
public struct ConversationMatch: Sendable, Equatable, Identifiable {
    /// The conversation's row.
    public var row: InboxRow
    /// The conversation's name, with the parts that match marked.
    public var title: HighlightedText

    /// Creates a match, for SwiftUI previews and tests.
    ///
    /// - Parameters:
    ///   - row: The conversation's row.
    ///   - title: Its name, with the parts that match marked.
    public init(row: InboxRow, title: HighlightedText) {
        self.row = row
        self.title = title
    }

    /// The conversation's ID.
    public var id: ConversationRecord.ID {
        row.id
    }
}

/// A message whose words match a search.
public struct MessageMatch: Sendable, Equatable, Identifiable {
    /// The message, by its conversation, author and identifier: open the conversation `id.conversationID` at it.
    public let id: MessageRecord.Key
    /// The row of the conversation the message is in, for its name and picture.
    public var row: InboxRow
    /// A part of the message's words on one line, with the parts that match marked.
    public var snippet: HighlightedText
    /// When the message was sent.
    public var date: Date

    /// Creates a match, for SwiftUI previews and tests.
    ///
    /// - Parameters:
    ///   - id: The message's key.
    ///   - row: The row of its conversation.
    ///   - snippet: A part of its words, with the parts that match marked.
    ///   - date: When it was sent.
    public init(id: MessageRecord.Key, row: InboxRow, snippet: HighlightedText, date: Date) {
        self.id = id
        self.row = row
        self.snippet = snippet
        self.date = date
    }
}

/// Matches what the person typed against an inbox's rows and its messages' documents.
enum SearchMatching {
    /// The rows whose names match `query`, in their order, leaving out requests.
    static func conversations(in rows: [InboxRow], matching query: SearchQuery) -> [ConversationMatch] {
        rows.compactMap { row in
            guard !row.isRequest, let title = query.match(in: row.summary.title) else { return nil }
            return ConversationMatch(row: row, title: title)
        }
    }

    /// The messages the search found, each with the row of its conversation, in the search's order. A message whose
    /// conversation has no row, or is a request, is left out.
    static func messages(
        in results: [MessageSearchResult],
        rows: [ConversationRecord.ID: InboxRow]
    ) -> [MessageMatch] {
        results.compactMap { result in
            guard let row = rows[result.key.conversationID], !row.isRequest else { return nil }
            return MessageMatch(id: result.key, row: row, snippet: result.snippet, date: result.date)
        }
    }

    /// `matches` with each one's row as `rows` hold it now; a match whose row is gone, or is a request now, is left
    /// out.
    static func refreshed(_ matches: [MessageMatch], rows: [ConversationRecord.ID: InboxRow]) -> [MessageMatch] {
        matches.compactMap { match in
            guard let row = rows[match.row.id], !row.isRequest else { return nil }
            var refreshed = match
            refreshed.row = row
            return refreshed
        }
    }
}
