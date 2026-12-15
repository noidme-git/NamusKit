/// N1051's fix (spec 5.12): it deletes `body`, its `{` and its `}`, and moves the lines between them one level out,
/// so the views of the block stand bare among the members (5.4).
///
/// ```
/// screen Home() {          screen Home() {
///   body {                   Text("Home")
///     Text("Home")         }
///   }
/// }
/// ```
///
/// A compiler gives a fix only when applying it removes the error and adds none (7.6), so the fix is given only for
/// the layout where unwrapping is plain, the one the canonical format prints:
///
/// - `body` starts its line, `{` ends it, and `}` stands alone on its line, so the two lines deleted hold no other
///   token and no comment.
/// - Each line between that holds more than spaces and tabs starts with one level of indentation, two spaces (6.3).
///   Every line moves out by the same two spaces, a block string's lines and its closing `"""` too, so a block string
///   keeps its value (4.11.5). A line of spaces and tabs alone keeps what it has beyond them.
/// - No doc comment stands before `body`. It documents the block, and would document the first view instead.
/// - No line between starts with `body` and then `{`: unwrapping one level would leave that block, and N1051 with it.
enum BodyBlockFix {
    /// One level of indentation (6.3).
    private static let level: [UInt8] = [ASCII.space, ASCII.space]

    /// The fix for the block whose `body`, `{` and `}` are the tokens `word`, `open` and `close` of `source`, or nil
    /// when its layout makes the fix uncertain.
    static func fix(in source: SourceFile, word: Token, open: Token, close: Token) -> Diagnostic.Fix? {
        let bytes = source.bytes
        guard !word.leadingTrivia.contains(where: { $0.kind == .docComment }),
              open.leadingTrivia.allSatisfy({ $0.kind == .whitespace }),
              let wordLine = lineStart(blankBefore: word.range.lowerBound, in: bytes),
              let firstLine = nextLine(blankAfter: open.range.upperBound, in: bytes),
              let closeLine = lineStart(blankBefore: close.range.lowerBound, in: bytes),
              let afterClose = nextLine(blankAfter: close.range.upperBound, in: bytes),
              firstLine <= closeLine, !holdsBodyBlock(from: firstLine, to: closeLine, in: bytes),
              let moves = levelsOut(from: firstLine, to: closeLine, in: bytes) else { return nil }
        let deletions = [wordLine..<firstLine] + moves + [closeLine..<afterClose]
        return Diagnostic.Fix(edits: deletions.map { Diagnostic.Fix.Edit(span: source.span($0), text: "") })
    }

    /// The start of the line that holds `offset`, when only spaces and tabs come before `offset` on it.
    private static func lineStart(blankBefore offset: Int, in bytes: [UInt8]) -> Int? {
        var start = offset
        while start > 0, isBlank(bytes[start - 1]) {
            start -= 1
        }
        return start == 0 || bytes[start - 1] == ASCII.lineFeed ? start : nil
    }

    /// The start of the line after the one that holds `offset`, or the end of the file, when only spaces and tabs
    /// come after `offset` on its line.
    private static func nextLine(blankAfter offset: Int, in bytes: [UInt8]) -> Int? {
        var end = offset
        while end < bytes.count, isBlank(bytes[end]) {
            end += 1
        }
        if end == bytes.count { return end }
        if bytes[end] == ASCII.carriageReturn, end + 1 < bytes.count {
            end += 1
        }
        return bytes[end] == ASCII.lineFeed ? end + 1 : nil
    }

    /// Whether a line from `start` up to `end` starts, after its spaces and tabs, with `body` and then `{`.
    private static func holdsBodyBlock(from start: Int, to end: Int, in bytes: [UInt8]) -> Bool {
        let word = Array(Keyword.body.rawValue.utf8)
        var line = start
        while line < end {
            let next = (bytes[line..<end].firstIndex(of: ASCII.lineFeed) ?? end - 1) + 1
            let text = bytes[line..<next].drop(while: isBlank)
            if text.starts(with: word), text.dropFirst(word.count).drop(while: isBlank).first == ASCII.openBrace {
                return true
            }
            line = next
        }
        return false
    }

    /// The level each line from `start` up to `end` loses: its first two bytes, when they are two spaces. Nil when a
    /// line that holds more than spaces and tabs doesn't start with them.
    private static func levelsOut(from start: Int, to end: Int, in bytes: [UInt8]) -> [Range<Int>]? {
        var levels: [Range<Int>] = []
        var line = start
        while line < end {
            let next = (bytes[line..<end].firstIndex(of: ASCII.lineFeed) ?? end - 1) + 1
            let text = bytes[line..<next]
            if text.starts(with: level) {
                levels.append(line..<line + level.count)
            } else if text.contains(where: { !isBlank($0) && $0 != ASCII.carriageReturn && $0 != ASCII.lineFeed }) {
                return nil
            }
            line = next
        }
        return levels
    }

    /// Whether `byte` is a space or a tab.
    private static func isBlank(_ byte: UInt8) -> Bool {
        byte == ASCII.space || byte == ASCII.tab
    }
}
