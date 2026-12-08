import Foundation

/// A document a search found, with the words that matched highlighted.
public struct SearchResult: Identifiable, Sendable, Hashable {
    /// The document's ID.
    public let id: String

    /// What sort of thing the document is.
    public let kind: SearchDocument.Kind

    /// What the document is in, or nil when it isn't in anything.
    public let container: String?

    /// The document's date.
    public let date: Date

    /// The document's title, whole, with the words that matched highlighted.
    public let title: HighlightedText

    /// A part of the document's body on one line, with the words that matched highlighted.
    ///
    /// It starts a few words before the first match when that's far into the body, and holds at most the query's
    /// ``SearchQuery/snippetLength`` characters, with "…" where text was left out. When only the title or the keywords
    /// matched, it's the start of the body.
    public let snippet: HighlightedText

    /// Creates a result, as a search does; for test doubles and previews.
    public init(
        id: String,
        kind: SearchDocument.Kind,
        container: String? = nil,
        date: Date,
        title: HighlightedText = HighlightedText(text: ""),
        snippet: HighlightedText = HighlightedText(text: "")
    ) {
        self.id = id
        self.kind = kind
        self.container = container
        self.date = date
        self.title = title
        self.snippet = snippet
    }
}

/// Text with the parts that matched a search marked by their offsets, so an app can show them its own way.
///
/// Offsets count characters as Swift's `Character` does: what a person sees as one letter, syllable or emoji. To make
/// the matches bold in SwiftUI:
///
/// ```swift
/// var styled = AttributedString(snippet.text)
/// for highlight in snippet.highlights {
///     let start = styled.characters.index(styled.startIndex, offsetBy: highlight.lowerBound)
///     let end = styled.characters.index(start, offsetBy: highlight.count)
///     styled[start..<end].inlinePresentationIntent = .stronglyEmphasized
/// }
/// ```
public struct HighlightedText: Sendable, Hashable {
    /// The text.
    public let text: String

    /// The parts of ``text`` that matched, as ranges of character offsets: sorted, and never overlapping.
    public let highlights: [Range<Int>]

    /// Creates highlighted text; for test doubles and previews.
    ///
    /// - Parameters:
    ///   - text: The text.
    ///   - highlights: The parts that matched, as ranges of character offsets in `text`, sorted and not overlapping.
    public init(text: String, highlights: [Range<Int>] = []) {
        self.text = text
        self.highlights = highlights
    }
}
