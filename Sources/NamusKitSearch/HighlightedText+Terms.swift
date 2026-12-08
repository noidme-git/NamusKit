extension HighlightedText {
    /// How many words before the first match an excerpt starts, when the match is far into the text.
    static let wordsBeforeMatch = 3

    /// `text` whole, with what `terms` match in it highlighted.
    init(_ text: String, highlighting terms: SearchTerms) {
        var text = text
        text.makeContiguousUTF8()
        self.init(text, tokens: Tokenizer.tokens(in: text), highlighting: terms)
    }

    /// `text` whole, with what `terms` match among its tokens highlighted.
    ///
    /// - Parameter tokens: The tokens of `text` itself, as ``Tokenizer/tokens(in:)`` read them.
    init(_ text: String, tokens: [Token], highlighting terms: SearchTerms) {
        let matches = terms.matches(in: tokens).map { Self.textRange(of: $0, in: tokens) }
        self.init(text: text, highlights: Self.offsets(of: matches, in: text))
    }

    /// A part of `text` around the first thing `terms` match, on one line, with what they match highlighted.
    ///
    /// It starts a few words before the first match when that's more than a third of `length` into the text, and holds
    /// at most `length` characters, ending at a word's end where it can. Each run of spaces and line breaks is one
    /// space, and "…" stands where text was left out. It's empty when `length` is 0 or less; a shorter length than 3,
    /// which couldn't hold a character between two ellipses, counts as 3.
    init(excerptOf text: String, highlighting terms: SearchTerms, length: Int) {
        guard length > 0 else {
            self.init(text: "")
            return
        }
        let length = max(3, length)
        var text = text
        text.makeContiguousUTF8()
        let tokens = Tokenizer.tokens(in: text)
        let tokenMatches = terms.matches(in: tokens)
        let matches = tokenMatches.map { Self.textRange(of: $0, in: tokens) }
        let start = Self.excerptStart(
            in: text,
            tokens: tokens,
            firstMatch: tokenMatches.first?.lowerBound,
            lead: length / 3
        )
        let hasLeadingEllipsis = start > text.startIndex
        let room = length - (hasLeadingEllipsis ? 1 : 0)
        var line = OneLine(text[start...], room: room, marking: matches)

        // Too long: cut at the last space that keeps at least half of what fits, leaving room for the closing "…".
        let isCut = line.count > room
        if isCut {
            let fits = max(1, room - 1)
            line.cut(at: line.spaces.last { $0 <= fits && $0 >= fits / 2 } ?? fits)
        }

        let shift = hasLeadingEllipsis ? 1 : 0
        let highlights = matches.compactMap { match -> Range<Int>? in
            guard let lower = line.lowerOffsets[match.lowerBound], lower < line.count else { return nil }
            let upper = min(line.upperOffsets[match.upperBound] ?? line.count, line.count)
            return upper > lower ? lower + shift..<upper + shift : nil
        }
        self.init(text: (hasLeadingEllipsis ? "…" : "") + line.text + (isCut ? "…" : ""), highlights: highlights)
    }

    /// Where the tokens at `positions` are in their text.
    private static func textRange(of positions: Range<Int>, in tokens: [Token]) -> Range<String.Index> {
        tokens[positions.lowerBound].range.lowerBound..<tokens[positions.upperBound - 1].range.upperBound
    }

    /// The character offsets of `ranges` in `text`. The ranges are sorted and don't overlap.
    private static func offsets(of ranges: [Range<String.Index>], in text: String) -> [Range<Int>] {
        var offsets: [Range<Int>] = []
        var index = text.startIndex
        var offset = 0
        for range in ranges {
            offset += text.distance(from: index, to: range.lowerBound)
            let length = text.distance(from: range.lowerBound, to: range.upperBound)
            offsets.append(offset..<offset + length)
            offset += length
            index = range.upperBound
        }
        return offsets
    }

    /// Where an excerpt of `text` starts: at the start or, when the first match is more than `lead` characters in, up
    /// to ``wordsBeforeMatch`` words before it, as many as fit in `lead`.
    private static func excerptStart(
        in text: String,
        tokens: [Token],
        firstMatch: Int?,
        lead: Int
    ) -> String.Index {
        guard let firstMatch else { return text.startIndex }
        let matchStart = tokens[firstMatch].range.lowerBound
        guard text.distance(from: text.startIndex, to: matchStart) > lead else { return text.startIndex }
        var first = firstMatch
        while first > 0, firstMatch - first < wordsBeforeMatch,
              text.distance(from: tokens[first - 1].range.lowerBound, to: matchStart) <= lead {
            first -= 1
        }
        return tokens[first].range.lowerBound
    }
}

/// Text on one line: each run of whitespace as one space, with none at either end, and where given places in the
/// original text are in it.
private struct OneLine {
    /// The line.
    private(set) var text = ""

    /// How many characters the line holds.
    private(set) var count = 0

    /// The offsets of the line's spaces: where it can be cut between words.
    private(set) var spaces: [Int] = []

    /// Where each match that starts in the line starts in it.
    private(set) var lowerOffsets: [String.Index: Int] = [:]

    /// Where each match that ends in the line ends in it.
    private(set) var upperOffsets: [String.Index: Int] = [:]

    /// Builds the line from `source`, only as far as one character past `room`, which is all it takes to know whether
    /// the line must be cut.
    init(_ source: Substring, room: Int, marking matches: [Range<String.Index>]) {
        let lowerBounds = Set(matches.map(\.lowerBound))
        let upperBounds = Set(matches.map(\.upperBound))
        var isSpacePending = false
        var index = source.startIndex
        for character in source {
            guard count <= room else { break }
            if upperBounds.contains(index) {
                upperOffsets[index] = count
            }
            if character.isWhitespace {
                isSpacePending = count > 0
            } else {
                if isSpacePending {
                    spaces.append(count)
                    append(" ")
                    isSpacePending = false
                }
                if lowerBounds.contains(index) {
                    lowerOffsets[index] = count
                }
                append(character)
            }
            index = source.utf8.index(index, offsetBy: character.utf8.count)
        }
        if index == source.endIndex, upperBounds.contains(index) {
            upperOffsets[index] = count
        }
    }

    /// Keeps the first `length` characters.
    mutating func cut(at length: Int) {
        text = String(text.prefix(length))
        count = min(count, length)
    }

    private mutating func append(_ character: Character) {
        text.append(character)
        count += 1
    }
}
