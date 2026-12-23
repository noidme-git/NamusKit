import Foundation
import NamusKitChatUI
import NamusKitSearch

/// A message a ``MessageSearch`` found: which message, a part of its words with what matched marked, and its date.
public struct MessageSearchResult: Sendable, Hashable {
    /// The message, by its conversation, author and identifier.
    public var key: MessageRecord.Key
    /// A part of its words on one line, with the parts that match marked.
    public var snippet: HighlightedText
    /// When it was sent, as its row in the results shows it.
    public var date: Date

    /// Creates a result.
    ///
    /// - Parameters:
    ///   - key: The message's key.
    ///   - snippet: A part of its words, with the parts that match marked.
    ///   - date: When it was sent.
    public init(key: MessageRecord.Key, snippet: HighlightedText, date: Date) {
        self.key = key
        self.snippet = snippet
        self.date = date
    }
}
