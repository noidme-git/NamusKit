/// What a query looks for, read from what a person typed: terms, each a run of keys (see ``Tokenizer``).
///
/// Outside quotation marks, text is read a word at a time, a word being what's between spaces. Each becomes a term
/// whose keys must appear in a row, so "e-mail" finds "e-mail" and "e mail", and whose last key may be the start of a
/// word.
/// Text in quotation marks is one term of whole words. A quotation mark that isn't closed reads as though it were, but
/// with its last key as the start of a word, as the person may still be typing it.
///
/// Every key goes to FTS5 inside a string, so nothing a person types is read as FTS5's syntax.
struct SearchTerms: Equatable, Sendable {
    /// Keys that must appear in a row: the last one whole, or as the start of a word for a prefix term.
    struct Term: Equatable, Sendable {
        /// The keys, in order. Never empty.
        var keys: [String]
        /// Whether the last key may be the start of a word.
        var isPrefix: Bool
    }

    /// The terms, in the order they were typed.
    private(set) var terms: [Term]

    /// The most keys a query looks for: a long paste is searched by its start.
    static let maximumKeyCount = 16

    /// The marks that start and end a quotation: straight, curly (as iOS's smart punctuation types them), low and
    /// angle quotation marks, and the fullwidth one.
    static let quotationMarks: Set<Character> = [
        "\"", "\u{201C}", "\u{201D}", "\u{201E}", "\u{201F}", "\u{00AB}", "\u{00BB}", "\u{FF02}"
    ]

    /// The terms in `text`, as a person typed it.
    init(parsing text: String) {
        var terms: [Term] = []
        var keyCount = 0
        var piece = ""
        var isQuoted = false

        func endTerm(isPrefix: Bool) {
            let keys = Tokenizer.keys(in: piece).prefix(Self.maximumKeyCount - keyCount)
            piece = ""
            guard !keys.isEmpty else { return }
            terms.append(Term(keys: Array(keys), isPrefix: isPrefix))
            keyCount += keys.count
        }

        for character in text {
            guard keyCount < Self.maximumKeyCount else { break }
            if Self.quotationMarks.contains(character) {
                // A closing mark ends a phrase of whole words; an opening one ends the word typed before it.
                endTerm(isPrefix: !isQuoted)
                isQuoted.toggle()
            } else if character.isWhitespace, !isQuoted {
                endTerm(isPrefix: true)
            } else {
                piece.append(character)
            }
        }
        // The last word, or a quotation still open, may still be being typed.
        endTerm(isPrefix: true)
        self.terms = terms
    }

    /// Terms as given.
    init(_ terms: [Term]) {
        self.terms = terms
    }

    /// Whether there's nothing to look for.
    var isEmpty: Bool {
        terms.isEmpty
    }

    /// The terms as an FTS5 query: every term must match.
    ///
    /// A prefix term asks for its keys whole too, `("bus" OR "bus"*)`, and a query of several terms asks for the terms
    /// in a row too, each matched as it is alone: `"nor"* + "gat"*` finds "north gate" while it's still being typed.
    /// Neither finds more documents, but BM25 counts each part that matches, so whole words rank above the starts of
    /// longer ones, and words together above words apart.
    var matchExpression: String {
        let required = terms.map { term in
            let phrase = Self.phrase(term.keys)
            return term.isPrefix ? "(\(phrase) OR \(phrase)*)" : phrase
        }
        guard terms.count > 1 else { return required.first ?? "" }
        // FTS5 reads strings joined by "+" as one phrase, and a "*" after any of them as the start of a word.
        let together = terms.map { Self.phrase($0.keys) + ($0.isPrefix ? "*" : "") }.joined(separator: " + ")
        return "(\(together) OR (\(required.joined(separator: " AND "))))"
    }

    /// Keys as an FTS5 phrase: a string, in which a quotation mark is written twice.
    static func phrase(_ keys: [String]) -> String {
        "\"" + keys.joined(separator: " ").replacing("\"", with: "\"\"") + "\""
    }

    /// Where the terms match among `tokens`: the positions of the tokens each match covers, sorted, with overlapping
    /// matches joined.
    ///
    /// It matches as FTS5 does: whole keys byte for byte, and a prefix key as the start of a key's bytes.
    func matches(in tokens: [Token]) -> [Range<Int>] {
        var found: [Range<Int>] = []
        for term in terms where term.keys.count <= tokens.count {
            for start in 0...(tokens.count - term.keys.count) where term.matches(tokens, at: start) {
                found.append(start..<start + term.keys.count)
            }
        }
        found.sort { $0.lowerBound < $1.lowerBound }
        var joined: [Range<Int>] = []
        for range in found {
            if let last = joined.last, range.lowerBound < last.upperBound {
                joined[joined.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
            } else {
                joined.append(range)
            }
        }
        return joined
    }
}

extension SearchTerms.Term {
    /// Whether the term matches the tokens starting at `start`.
    func matches(_ tokens: [Token], at start: Int) -> Bool {
        for (offset, key) in keys.enumerated() {
            let tokenKey = tokens[start + offset].key.utf8
            let isWhole = offset < keys.count - 1 || !isPrefix
            let isMatch = isWhole ? tokenKey.elementsEqual(key.utf8) : tokenKey.starts(with: key.utf8)
            if !isMatch {
                return false
            }
        }
        return true
    }
}
