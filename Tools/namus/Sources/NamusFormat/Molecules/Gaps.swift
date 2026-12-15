import NamusSyntax

/// A comment, as the canonical format writes it (6.9), and where the source holds it.
struct Comment: Equatable {
    /// The text, from its `//`: in NFC, with no white space at its end.
    let text: String
    /// Its bytes in the source.
    let range: Range<Int>
    /// Whether a blank line comes before it in the source: after the comment before it, or after the line the gap
    /// starts on. A trailing comment has none.
    let blankBefore: Bool
}

/// What stands between a token and the one before it, line ends aside: the comments and the blank lines of the
/// source (spec 6.6, 6.8).
struct Gap: Equatable {
    /// A comment on the line of the token before the gap, after it: a trailing comment.
    var trailing: Comment?
    /// The comments on lines of their own, in order.
    var ownLine: [Comment] = []
    /// Whether a blank line comes directly before the token: after the last own-line comment, or after the line the
    /// gap starts on when it has none.
    var blankBeforeToken = false

    /// Whether the gap holds a comment.
    var hasComments: Bool { trailing != nil || !ownLine.isEmpty }
}

/// The gaps of a file: one before each token that is not a line end, read from the tokens' trivia.
struct Gaps {
    /// Each token's gap; a line end's is empty, since its trivia belongs to the gap of the token after it.
    private let gaps: [Gap]

    init(_ tree: LayoutTree) {
        var gaps = Array(repeating: Gap(), count: tree.tokens.count)
        var reading = GapReading(startOfFile: true)
        for (index, token) in tree.tokens.enumerated() {
            for trivia in token.leadingTrivia { reading.read(trivia, in: tree.source) }
            if token.kind == .newline {
                reading.endLine()
            } else {
                gaps[index] = reading.gap
                reading = GapReading(startOfFile: false)
            }
        }
        self.gaps = gaps
    }

    /// The gap before the token at `index`.
    subscript(_ index: Int) -> Gap { gaps[index] }

    /// Whether a comment stands in a gap before a token after `start` and up to `end`: inside a list or a block
    /// that runs from `start` to `end`.
    func hasComments(after start: Int, through end: Int) -> Bool {
        guard start < end else { return false }
        return gaps[(start + 1)...end].contains { $0.hasComments }
    }
}

/// Reads one gap, piece by piece.
private struct GapReading {
    /// The comments read so far.
    private var comments = Gap()
    /// Whether a line has ended since the token before the gap.
    private var lineEnded: Bool
    /// Whether the current line has held nothing but white space so far.
    private var lineIsEmpty: Bool
    /// Whether a blank line came since the last comment.
    private var blankPending = false

    init(startOfFile: Bool) {
        lineEnded = startOfFile
        lineIsEmpty = startOfFile
    }

    /// The gap read so far, as it stands before the token that ends it.
    var gap: Gap {
        var gap = comments
        gap.blankBeforeToken = blankPending
        return gap
    }

    /// Reads a piece of trivia.
    mutating func read(_ trivia: Trivia, in source: SourceFile) {
        switch trivia.kind {
        case .whitespace:
            break
        case .lineTerminator:
            endLine()
        case .lineComment, .docComment:
            let text = LiteralSpelling.comment(String(decoding: source.bytes[trivia.range], as: UTF8.self))
            if lineEnded {
                comments.ownLine.append(Comment(text: text, range: trivia.range, blankBefore: blankPending))
            } else {
                comments.trailing = Comment(text: text, range: trivia.range, blankBefore: false)
            }
            blankPending = false
            lineIsEmpty = false
        }
    }

    /// Reads a line end.
    mutating func endLine() {
        if lineEnded, lineIsEmpty { blankPending = true }
        lineEnded = true
        lineIsEmpty = true
    }
}
