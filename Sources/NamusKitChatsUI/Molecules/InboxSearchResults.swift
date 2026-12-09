import Foundation
import NamusKitMessaging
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
    public var id: Conversation.ID {
        row.id
    }
}

/// A message whose words match a search.
public struct MessageMatch: Sendable, Equatable, Identifiable {
    /// What identifies a match: its message, in its conversation.
    public struct ID: Sendable, Hashable {
        /// The conversation the message is in.
        public var conversationID: Conversation.ID
        /// The message.
        public var messageID: Message.ID
    }

    /// The message.
    private let messageID: Message.ID
    /// The row of the conversation the message is in, for its name and picture.
    public var row: InboxRow
    /// A part of the message's words on one line, with the parts that match marked.
    public var snippet: HighlightedText
    /// When the message was sent.
    public var date: Date

    /// Creates a match, for SwiftUI previews and tests.
    ///
    /// - Parameters:
    ///   - messageID: The message's ID.
    ///   - row: The row of its conversation.
    ///   - snippet: A part of its words, with the parts that match marked.
    ///   - date: When it was sent.
    public init(messageID: Message.ID, row: InboxRow, snippet: HighlightedText, date: Date) {
        self.messageID = messageID
        self.row = row
        self.snippet = snippet
        self.date = date
    }

    /// The message's ID, in its conversation: open the conversation `id.conversationID` at `id.messageID`.
    public var id: ID {
        ID(conversationID: row.id, messageID: messageID)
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

    /// The messages the index found, each with the row of its conversation, in the index's order. A result that isn't
    /// a message's document, or whose conversation has no row or is a request, is left out.
    static func messages(in results: [SearchResult], rows: [Conversation.ID: InboxRow]) -> [MessageMatch] {
        results.compactMap { result in
            guard let ids = MessageDocument.ids(of: result), let row = rows[ids.conversation], !row.isRequest else {
                return nil
            }
            return MessageMatch(messageID: ids.message, row: row, snippet: result.snippet, date: result.date)
        }
    }

    /// `matches` with each one's row as `rows` hold it now; a match whose row is gone, or is a request now, is left
    /// out.
    static func refreshed(_ matches: [MessageMatch], rows: [Conversation.ID: InboxRow]) -> [MessageMatch] {
        matches.compactMap { match in
            guard let row = rows[match.row.id], !row.isRequest else { return nil }
            var refreshed = match
            refreshed.row = row
            return refreshed
        }
    }
}
