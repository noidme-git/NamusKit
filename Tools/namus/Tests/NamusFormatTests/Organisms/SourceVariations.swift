import NamusSyntax
import NamusTestSupport

/// A source file written another way: with other white space and line ends, which keeps Parse(x) (6.1), or with
/// comments added.
enum SourceVariations {
    /// `file` with its white space and line ends written another way: each run of spaces and tabs replaced, each
    /// line end written as LF or CR LF, and spaces put at the end of some lines. Its tokens, comments and blank lines
    /// stay as they were, so Parse gives the same result (6.1).
    static func respaced(_ file: SourceFile, using random: inout SeededRandom) -> SourceFile {
        let bytes = file.bytes
        var written: [UInt8] = []
        var atLineStart = true
        func blanks(_ count: Int) -> [UInt8] {
            (0..<count).map { _ in Bool.random(using: &random) ? UInt8(ascii: " ") : UInt8(ascii: "\t") }
        }
        func lineEnd() -> [UInt8] {
            Array(repeating: UInt8(ascii: " "), count: Int.random(in: 0...2, using: &random))
                + (Bool.random(using: &random) ? [UInt8(ascii: "\r"), UInt8(ascii: "\n")] : [UInt8(ascii: "\n")])
        }
        for token in Lexer.lex(file).tokens {
            for trivia in token.leadingTrivia {
                switch trivia.kind {
                case .whitespace: written += blanks(Int.random(in: atLineStart ? 0...8 : 1...3, using: &random))
                case .lineTerminator: written += lineEnd()
                case .lineComment, .docComment: written += bytes[trivia.range]
                }
                atLineStart = trivia.kind == .lineTerminator
            }
            written += token.kind == .newline ? lineEnd() : Array(bytes[token.range])
            atLineStart = token.kind == .newline
        }
        return SourceFile(path: file.path, bytes: written)
    }

    /// `file` with line ends put after some tokens that a line can't end at (4.7): an opening `(` or `[`, a comma, an
    /// operator, `=`, `:`, `->` or `=>`. No line end there makes a NEWLINE token, and none is put before a comment or
    /// where a line already ends, so the tokens, the comments and the blank lines of 6.6 stay as they were and Parse
    /// gives the same result.
    static func rewrapped(_ file: SourceFile, using random: inout SeededRandom) -> SourceFile {
        let bytes = file.bytes
        let tokens = Lexer.lex(file).tokens
        let breakable: Set<Punctuator> = [
            .openParenthesis, .openBracket, .comma, .equals, .colon, .doubleAmpersand, .doubleBar, .plus, .asterisk,
            .doubleQuestionMark, .doubleEquals, .arrow, .fatArrow
        ]
        var written: [UInt8] = []
        for (index, token) in tokens.enumerated() {
            var afterBreakable = false
            if index > 0, case .punctuator(let mark) = tokens[index - 1].kind {
                afterBreakable = breakable.contains(mark)
            }
            let quiet = token.leadingTrivia.allSatisfy { $0.kind == .whitespace }
            if afterBreakable, quiet, token.kind != .endOfFile, Int.random(in: 0..<3, using: &random) == 0 {
                written.append(UInt8(ascii: "\n"))
                written += Array(repeating: UInt8(ascii: " "), count: Int.random(in: 0...8, using: &random))
            } else {
                for trivia in token.leadingTrivia { written += bytes[trivia.range] }
            }
            written += bytes[token.range]
        }
        return SourceFile(path: file.path, bytes: written)
    }

    /// `file` with up to three comments added: at the end of a line, or on a line of its own before a line, after a
    /// blank line or not, as `//` or `///`.
    static func commented(_ file: SourceFile, using random: inout SeededRandom) -> SourceFile {
        var lines = String(decoding: file.bytes, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
        for number in 0..<Int.random(in: 1...3, using: &random) {
            let line = Int.random(in: 0..<max(lines.count - 1, 1), using: &random)
            let indent = String(lines[line].prefix { $0 == " " })
            switch Int.random(in: 0..<4, using: &random) {
            case 0: lines[line] += " // note \(number)"
            case 1: lines.insert(indent + "// note \(number)", at: line)
            case 2: lines.insert(contentsOf: ["", indent + "// note \(number)"], at: line)
            default: lines.insert(indent + "/// note \(number)", at: line)
            }
        }
        return SourceFile(path: file.path, text: lines.joined(separator: "\n"))
    }
}
