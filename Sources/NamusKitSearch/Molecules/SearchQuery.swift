/// What to search for, as a person typed it, and which documents to search.
///
/// The text is read as words, and each is found as the start of a word: "gate" finds "gate" and "gateway", and
/// "nor gat" finds "the north gate". Every word must match, in any order and in any field. Words in quotation marks
/// must match whole and in a row: `"north gate"` finds "the north gate" but not "the gate to the north". Words joined
/// by punctuation, such as "e-mail", match in a row too.
///
/// Case, accents and the ways keyboards type one word differently don't matter, nor do variation selectors and skin
/// tones on emoji. Nothing typed is read as search syntax, so any text is safe to search for.
///
/// ```swift
/// let results = try await index.results(for: SearchQuery(searchText, filter: .container(conversationID)))
/// ```
public struct SearchQuery: Sendable, Hashable, ExpressibleByStringLiteral {
    /// How results are ordered.
    public enum Order: Sendable, Hashable {
        /// The best matches first, by BM25: matches in the title count most, then those in the keywords, then those in
        /// the body, and whole words and words together count more than the starts of words and words apart. Among
        /// equally good matches, newer documents come first.
        case relevance

        /// The newest documents first, as for stepping through the matches in one conversation.
        case newestFirst
    }

    /// The text to search for, as the person typed it.
    public var text: String

    /// Which documents to search.
    public var filter: SearchFilter

    /// How results are ordered.
    public var order: Order

    /// How many characters a result's snippet holds at most, its ellipses included, or nil to leave snippets empty,
    /// which makes a search that needs only the documents' IDs faster. A length below 3 counts as 3.
    public var snippetLength: Int?

    /// Creates a query.
    ///
    /// - Parameters:
    ///   - text: The text to search for, as the person typed it.
    ///   - filter: Which documents to search; every document by default.
    ///   - order: How results are ordered; the best matches first by default.
    ///   - snippetLength: How many characters a result's snippet holds at most, or nil for no snippets; 120 by
    ///     default.
    public init(_ text: String, filter: SearchFilter = .all, order: Order = .relevance, snippetLength: Int? = 120) {
        self.text = text
        self.filter = filter
        self.order = order
        self.snippetLength = snippetLength
    }

    /// Creates a query for every document, the best matches first, from a string literal.
    public init(stringLiteral value: String) {
        self.init(value)
    }

    /// Whether the text has nothing to search for, such as only spaces or punctuation. Such a query finds nothing.
    public var isEmpty: Bool {
        SearchTerms(parsing: text).isEmpty
    }

    /// Matches the query against one text, as the index matches a document: the text with what matched highlighted,
    /// or nil when a word of the query isn't in it, or the query has nothing to search for.
    ///
    /// Use it for text an app holds and filters itself, such as a list of names, so the list and the index find the
    /// same things. The filter and the order play no part.
    ///
    /// ```swift
    /// let query = SearchQuery(searchText)
    /// let found = contacts.compactMap { contact in
    ///     query.match(in: contact.name).map { (contact, $0) }
    /// }
    /// ```
    public func match(in text: String) -> HighlightedText? {
        let terms = SearchTerms(parsing: self.text)
        guard !terms.isEmpty else { return nil }
        var text = text
        text.makeContiguousUTF8()
        let tokens = Tokenizer.tokens(in: text)
        guard terms.areAllFound(in: tokens) else { return nil }
        return HighlightedText(text, tokens: tokens, highlighting: terms)
    }
}
