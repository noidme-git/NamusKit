import Foundation
import NamusFormat
import NamusSyntax
import Testing

/// The four properties of 6.1, over every source file of the conformance corpus that reads clean, and over files
/// that nest or run as far as the lexical limits let them.
struct FormatPropertyTests {
    /// Every `.nms` file of the corpus that reads with no lexical or syntax error.
    static let corpus: [SourceFile] = {
        let folder = FormatCorpus.folder.appending(path: "vectors")
        guard let paths = FileManager.default.enumerator(atPath: folder.path) else { return [] }
        return paths.compactMap { $0 as? String }.filter { $0.hasSuffix(".nms") }.sorted().compactMap { path in
            guard let data = try? Data(contentsOf: folder.appending(path: path)) else { return nil }
            let file = SourceFile(path: path, bytes: Array(data))
            return Parser.parse(file).firstError == nil ? file : nil
        }
    }()

    @Test func theCorpusHoldsManyCleanFiles() {
        #expect(Self.corpus.count > 300)
    }

    @Test func formattingTwiceGivesWhatFormattingOnceGave() {
        for file in Self.corpus {
            guard let once = Self.formatted(file) else {
                Issue.record("\(file.path): refused")
                continue
            }
            let canonical = SourceFile(path: file.path, bytes: once)
            #expect(Parser.parse(canonical).firstError == nil, "\(file.path)")
            #expect(Self.formatted(canonical) == once, "\(file.path)")
        }
    }

    @Test func everyCommentIsKeptOnceWithItsText() {
        for file in Self.corpus {
            guard let once = Self.formatted(file) else { continue }
            #expect(Self.comments(of: file) == Self.comments(of: SourceFile(path: file.path, bytes: once)),
                    "\(file.path)")
        }
    }

    @Test func namesLiteralsAndPunctuatorsAreKept() {
        // Members, modifiers and imports move, so the tokens are compared as multisets. Commas and parentheses
        // are left out: a broken list gains trailing commas, and a call before its block loses `()` (6.2).
        for file in Self.corpus {
            guard let once = Self.formatted(file) else { continue }
            #expect(Self.words(of: file) == Self.words(of: SourceFile(path: file.path, bytes: once)), "\(file.path)")
        }
    }

    @Test func spacingAFileAnotherWayPrintsTheSameBytes() {
        // FP3: two files with equal Parse results print the same bytes. Each file is written again with other
        // white space and line ends, which keeps its tokens, comments and blank lines.
        var random = SeededRandom(seed: 61)
        for file in Self.corpus {
            guard let once = Self.formatted(file) else { continue }
            for _ in 0..<2 {
                let respaced = Self.respaced(file, using: &random)
                guard respaced.bytes.count <= Lexer.maximumFileBytes else { continue }
                #expect(Self.formatted(respaced) == once, "\(file.path), seed 61")
            }
        }
    }

    @Test func aCommentWhereverTheParserTakesOneIsPrintedOnceAndStays() {
        // Comments put at the ends of lines and on lines of their own across the corpus: wherever the parser finds
        // no N1035, the formatter places the comment (6.8), keeps it once, and prints a file that formats the same
        // again, however it is spaced.
        var random = SeededRandom(seed: 67)
        var placed = 0
        for file in Self.corpus {
            for _ in 0..<3 {
                let commented = Self.commented(file, using: &random)
                guard commented.bytes.count <= Lexer.maximumFileBytes / 2,
                      Parser.parse(commented).firstError == nil else { continue }
                placed += 1
                guard let once = Self.formatted(commented) else {
                    Issue.record("\(file.path), seed 67: refused \(String(decoding: commented.bytes, as: UTF8.self))")
                    return
                }
                let canonical = SourceFile(path: file.path, bytes: once)
                #expect(Self.comments(of: canonical) == Self.comments(of: commented), "\(file.path), seed 67")
                #expect(Self.formatted(canonical) == once, "\(file.path), seed 67")
                #expect(Self.formatted(Self.respaced(commented, using: &random)) == once, "\(file.path), seed 67")
            }
        }
        #expect(placed > 300)
    }

    // MARK: - Size and nesting

    /// A construct repeated with no bracket around each repeat, so that only the file's size bounds how deep the
    /// tree it makes is, or how long it runs.
    enum Chain: String, CaseIterable, Sendable {
        case conditionals, coalescing, elseIfs, typeArguments, additions, members, calls, indexes, modifiers

        /// The file, with as many repeats as fit in `bytes`: `prefix`, `unit` repeated, `middle`, `closer` repeated
        /// as often, and `suffix`.
        func file(upTo bytes: Int) -> SourceFile {
            let piece = pieces
            let repeats = (bytes - (piece[0] + piece[2] + piece[4]).utf8.count) / (piece[1] + piece[3]).utf8.count
            let text = piece[0] + String(repeating: piece[1], count: repeats) + piece[2]
                + String(repeating: piece[3], count: repeats) + piece[4]
            return SourceFile(path: "A.nms", text: text)
        }

        /// The file's prefix, unit, middle, closer and suffix.
        private var pieces: [String] {
            let function = "func f(a: integer?) -> integer {\n  return "
            let action = "screen A() {\n  action go() {\n    "
            let view = "screen A() {\n  body {\n    "
            return switch self {
            case .conditionals: [function, "a ? ", "1", " : 2", "\n}\n"]
            case .coalescing: [function, "a ?? ", "1", "", "\n}\n"]
            case .elseIfs:
                [action + "if a {\n      go()\n    }", " else if a {\n      go()\n    }", "", "", "\n  }\n}\n"]
            case .typeArguments: ["type A {\n  items: ", "list<", "integer", ">", " plain\n}\n"]
            case .additions: [function, "a + ", "a", "", "\n}\n"]
            case .members: [function + "a", ".b", "", "", "\n}\n"]
            case .calls: [function + "f", "()", "", "", "\n}\n"]
            case .indexes: [function + "a", "[0]", "", "", "\n}\n"]
            case .modifiers: [view + "Text(\"a\")", "\n      .bold()", "", "", "\n  }\n}\n"]
            }
        }
    }

    @Test(arguments: Chain.allCases)
    func aChainAsLongAsTheSizeLimitFormats(chain: Chain) {
        let largest = chain.file(upTo: Lexer.maximumFileBytes)
        #expect(Self.formatted(largest) != nil)
        // A smaller file, so that its canonical form, which may be longer, is still under the limit.
        let file = chain.file(upTo: Lexer.maximumFileBytes / 8)
        guard let once = Self.formatted(file) else {
            Issue.record("\(chain): refused")
            return
        }
        #expect(Self.formatted(SourceFile(path: "A.nms", bytes: once)) == once)
    }

    @Test func aFileNestedAsDeepAsTheLimitFormats() throws {
        // The function's block and 63 calls: 64 brackets open at once, the most a file may have (4.7).
        let calls = String(repeating: "total(", count: 63) + "1" + String(repeating: ")", count: 63)
        let file = SourceFile(path: "A.nms", text: "func f(a: integer) -> integer {\n  return \(calls)\n}\n")
        #expect(Parser.parse(file).firstError == nil)
        let once = try #require(Self.formatted(file))
        let canonical = String(decoding: once, as: UTF8.self)
        #expect(canonical.hasPrefix("func f(a: integer) -> integer {\n  return total(\n    total(\n      total(\n"))
        #expect(canonical.split(separator: "\n").allSatisfy { $0.unicodeScalars.count <= 140 })
        #expect(Self.formatted(SourceFile(path: "A.nms", bytes: once)) == once)
    }

    // MARK: - Helpers

    /// The canonical form of `file`, or nil when it is refused.
    static func formatted(_ file: SourceFile) -> [UInt8]? {
        if case .formatted(let bytes) = CanonicalFormat.format(file) { bytes } else { nil }
    }

    /// The texts of the file's comments as the canonical format writes them, sorted.
    static func comments(of file: SourceFile) -> [String] {
        Lexer.lex(file).tokens.flatMap(\.leadingTrivia)
            .filter { $0.kind == .lineComment || $0.kind == .docComment }
            .map { LiteralSpelling.comment(String(decoding: file.bytes[$0.range], as: UTF8.self)) }
            .sorted()
    }

    /// The file's names, numbers, literals as the canonical format writes them, and punctuators other than commas
    /// and parentheses, sorted.
    static func words(of file: SourceFile) -> [String] {
        let bytes = file.bytes
        return Lexer.lex(file).tokens.compactMap { token -> String? in
            let text = String(decoding: bytes[token.range], as: UTF8.self)
            switch token.kind {
            case .newline, .endOfFile, .unread: return nil
            case .punctuator(let punctuator):
                return [.comma, .openParenthesis, .closeParenthesis].contains(punctuator) ? nil : text
            case .stringLiteral: return LiteralSpelling.string(token, in: bytes)
            case .durationLiteral: return LiteralSpelling.duration(token, in: bytes)
            case .blockStringLiteral: return LiteralSpelling.blockStringLines(token, in: bytes)?.joined(separator: "\n")
            default: return text
            }
        }.sorted()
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
}
