import NamusTestSupport
import Testing
@testable import NamusSyntax

/// Properties of reading any bytes at all: reading always ends, within a fixed budget of cases and time; the tokens
/// and their ignored text cover the file exactly once, in order, so printing them gives back the input; the stop
/// point, the unread text and every diagnostic's span agree with each other and lie in the file. And valid tokens
/// written with spaces between them read back as themselves.
@Suite(.timeLimit(.minutes(1)))
struct LexerPropertyTests {
    private static let cases = 3_000

    /// Pieces of source text that sit at the edges of the lexical grammar, as bytes.
    private static let pieces: [[UInt8]] = {
        let texts = [
            "a", "Z", "x1", "screen", "let", "in", "case", ".", "..", "...", "?", "?.", "??", "+", "++", "+=", "-",
            "--", "->", "=", "==", "===", "=>", "!", "!=", "!==", "<", "<=", ">", ">=", "&", "&&", "|", "||", "/",
            "//", "///", "*", "*=", "%", "$", "_", "_a", "a_b", "(", ")", "[", "]", "{", "}", ",", ":", ";", "'",
            "#", "`", "~", "^", "\\", "0", "007", "1", "42", "1.5", ".5", "1.", "1.2.3", "1e5", "90s", "2m", "5d",
            "500ms", "9007199254740993", "\"", "\"\"\"", "\"abc\"", "\"{name}\"", "\"{\"", "{a.b}", "{a[0]}", "\\{",
            "\\u{41}", "\\u{D800}", "\\u{110000}", "\\q", "\\n", "\\t", " ", "  ", "\t", "\n", "\r\n", "\r",
            "@", "@sha256:", "@sha256:" + String(repeating: "0f", count: 32), "@sha256:ABC", "@md5:ab", "é",
            "e\u{301}", "\u{915}\u{93C}", "\u{20B9}", "\u{200D}", "\u{200C}", "\u{FE0F}", "\u{E0041}", "\u{E0100}",
            "\u{202E}", "\u{AD}", "\u{FEFF}", "\u{1F600}", "\u{85}", "\u{2028}", "\u{0}", "\u{7F}"
        ]
        let malformed: [[UInt8]] = [[0xFF], [0xC0, 0x80], [0xED, 0xA0, 0x80], [0xE2, 0x82], [0x80], [0xF4, 0x90]]
        return texts.map { Array($0.utf8) } + malformed
    }()

    /// Source-like bytes: up to 40 pieces, now and then a random byte between them.
    private static func sourceLikeBytes(using random: inout SeededRandom) -> [UInt8] {
        var bytes: [UInt8] = []
        for _ in 0..<Int.random(in: 0...40, using: &random) {
            if Int.random(in: 0..<8, using: &random) == 0 {
                bytes.append(UInt8.random(in: 0...255, using: &random))
            } else {
                bytes += pieces.randomElement(using: &random) ?? []
            }
        }
        return bytes
    }

    /// Up to 64 bytes, each any value.
    private static func randomBytes(using random: inout SeededRandom) -> [UInt8] {
        (0..<Int.random(in: 0...64, using: &random)).map { _ in UInt8.random(in: 0...255, using: &random) }
    }

    /// What is wrong with the read of `bytes`, or nil when every property holds.
    private static func violation(_ bytes: [UInt8]) -> String? {
        let lexed = Lexer.lex(SourceFile(path: "Any.nms", bytes: bytes))
        guard printed(lexed) == bytes else { return "printing doesn't give back the input" }
        if let problem = coverProblem(lexed) ?? stopProblem(lexed) { return problem }
        for diagnostic in lexed.diagnostics + lexed.valueChecks {
            guard diagnostic.file == "Any.nms", case .span(let span)? = diagnostic.location else {
                return "\(diagnostic.code) has no span in the file"
            }
            guard span.start <= span.end, span.end <= bytes.count, lexed.source.span(span.range) == span else {
                return "\(diagnostic.code) has the span \(span)"
            }
        }
        return nil
    }

    /// Each token and run of ignored text starts where the one before ends, and is one the grammar allows there.
    private static func coverProblem(_ lexed: LexedFile) -> String? {
        let bytes = lexed.source.bytes
        var offset = 0
        for (index, token) in lexed.tokens.enumerated() {
            for trivia in token.leadingTrivia {
                guard trivia.range.lowerBound == offset, !trivia.range.isEmpty else { return "trivia at \(offset)" }
                guard isWellFormed(trivia, in: bytes) else { return "the trivia \(trivia.kind) at \(offset)" }
                offset = trivia.range.upperBound
            }
            guard token.range.lowerBound == offset else { return "a gap or an overlap before token \(index)" }
            offset = token.range.upperBound
            let isLast = index == lexed.tokens.count - 1
            switch token.kind {
            case .endOfFile:
                guard isLast, token.range.isEmpty else { return "an end of file that isn't the last token" }
            case .newline:
                guard !isLast, [[0x0A], [0x0D, 0x0A]].contains(Array(bytes[token.range])) else {
                    return "a NEWLINE token that isn't a line terminator"
                }
            default:
                guard !isLast, !token.range.isEmpty else { return "an empty token, or no end of file" }
            }
        }
        return offset == bytes.count ? nil : "the tokens end at \(offset) of \(bytes.count)"
    }

    /// The stop point, the unread text and the tokens before it agree.
    private static func stopProblem(_ lexed: LexedFile) -> String? {
        let count = lexed.source.bytes.count
        let unread = lexed.tokens.filter { $0.kind == .unread }
        guard let stop = lexed.stop else { return unread.isEmpty ? nil : "unread text with no stop" }
        guard stop.offset <= stop.detectionPoint, stop.detectionPoint <= count else {
            return "the stop point \(stop.offset) and the detection point \(stop.detectionPoint)"
        }
        guard unread.map(\.range) == (stop.offset < count ? [stop.offset..<count] : []) else {
            return "the unread text doesn't run from the stop point to the end"
        }
        let read = lexed.tokens.filter { $0.kind != .unread && $0.kind != .endOfFile }
        return read.allSatisfy { $0.range.upperBound <= stop.offset } ? nil : "a token past the stop point"
    }

    private static func isWellFormed(_ trivia: Trivia, in bytes: [UInt8]) -> Bool {
        let text = Array(bytes[trivia.range])
        switch trivia.kind {
        case .whitespace:
            return text.allSatisfy { $0 == ASCII.space || $0 == ASCII.tab }
        case .lineTerminator:
            return text == [ASCII.lineFeed] || text == [ASCII.carriageReturn, ASCII.lineFeed]
        case .lineComment, .docComment:
            let opening = trivia.kind == .docComment ? Array("///".utf8) : Array("//".utf8)
            return text.starts(with: opening) && !text.contains(ASCII.lineFeed) && !text.contains(ASCII.carriageReturn)
        }
    }

    @Test func sourceLikeBytesReadWholeAndPrintBack() {
        checkProperty(cases: Self.cases, seed: 11, generate: Self.sourceLikeBytes) { Self.violation($0) == nil }
    }

    @Test func randomBytesReadWholeAndPrintBack() {
        checkProperty(cases: Self.cases, seed: 12, generate: Self.randomBytes) { Self.violation($0) == nil }
    }

    @Test func filesAtTheSizeLimitReadWholeInTime() {
        var random = SeededRandom(seed: 13)
        for size in [Lexer.maximumFileBytes - 1, Lexer.maximumFileBytes, Lexer.maximumFileBytes + 1] {
            var bytes: [UInt8] = []
            while bytes.count < size { bytes += Self.sourceLikeBytes(using: &random) }
            bytes.removeLast(bytes.count - size)
            #expect(Self.violation(bytes) == nil, "\(size) bytes")
        }
    }

    // MARK: Valid tokens read back as themselves

    /// One generated piece of a valid line: one token, or an empty pair of brackets, which stays balanced when
    /// a failing case is made small.
    struct Piece: Sendable, CustomStringConvertible {
        let tokens: [WrittenToken]
        var description: String { tokens.map(\.text).joined(separator: " ") }
    }

    /// A token as a listing names its kind (12.1.1), and its text.
    struct WrittenToken: Sendable {
        let kind: String
        let text: String
    }

    private static func validPieces(using random: inout SeededRandom) -> [Piece] {
        (0..<Int.random(in: 0...30, using: &random)).map { _ in validPiece(using: &random) }
    }

    private static func validPiece(using random: inout SeededRandom) -> Piece {
        func one(_ kind: String, _ text: String) -> Piece { Piece(tokens: [.init(kind: kind, text: text)]) }
        let digits = "0123456789"
        func integer() -> String {
            let length = Int.random(in: 0...6, using: &random)
            guard length > 0 else { return "0" }
            let rest = (1..<length).compactMap { _ in digits.randomElement(using: &random) }
            return String(digits.dropFirst().randomElement(using: &random) ?? "1") + String(rest)
        }
        switch Int.random(in: 0..<9, using: &random) {
        case 0:
            let letters = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"
            let tail = (0..<Int.random(in: 0...8, using: &random))
                .compactMap { _ in (letters + digits).randomElement(using: &random) }
            return one("Name", String(letters.randomElement(using: &random) ?? "a") + String(tail))
        case 1: return one("IntegerLiteral", integer())
        case 2: return one("DecimalLiteral", integer() + "." + String(integer().reversed()))
        case 3: return one("DurationLiteral", integer() + (["s", "m", "h"].randomElement(using: &random) ?? "s"))
        case 4:
            let parts = [
                "abc", " ", "é", "\u{915}\u{93C}", "\u{20B9}", "\\n", "\\t", "\\\"", "\\\\", "\\{", "\\u{1F600}",
                "{price}", "{item.title}", "{rows[0].title}", "}", "\u{200D}", "\u{FE0F}"
            ]
            let body = (0..<Int.random(in: 0...6, using: &random))
                .compactMap { _ in parts.randomElement(using: &random) }
            return one("StringLiteral", "\"" + body.joined() + "\"")
        case 5:
            let hex = "0123456789abcdef"
            return one("GenHash", "@sha256:" + String((0..<64).compactMap { _ in hex.randomElement(using: &random) }))
        case 6:
            let pairs = [("(", ")"), ("[", "]"), ("{", "}")]
            let (open, close) = pairs.randomElement(using: &random) ?? ("(", ")")
            return Piece(tokens: [.init(kind: "Punctuator", text: open), .init(kind: "Punctuator", text: close)])
        default:
            let brackets: Set<Punctuator> = [
                .openParenthesis, .closeParenthesis, .openBracket, .closeBracket, .openBrace, .closeBrace
            ]
            let spelling = Punctuator.allCases.filter { !brackets.contains($0) }.randomElement(using: &random)
            return one("Punctuator", spelling?.rawValue ?? "+")
        }
    }

    @Test func validTokensWithSpacesBetweenReadBackAsThemselves() {
        checkProperty(cases: Self.cases, seed: 14, generate: Self.validPieces) { pieces in
            let expected = pieces.flatMap(\.tokens).map { "\($0.kind) \($0.text)" }
            let text = pieces.map(\.description).joined(separator: " ")
            let lexed = Lexer.lex(SourceFile(path: "Valid.nms", text: text))
            let kinds = lexed.tokenListing.split(separator: "\n")
                .map { $0.split(separator: " ").dropFirst().first ?? "" }
            let read = zip(lexed.tokens, kinds).map { token, kind in
                "\(kind) \(String(decoding: lexed.source.bytes[token.range], as: UTF8.self))"
            }
            return lexed.stop == nil && kinds.count == lexed.tokens.count - 1 && read == expected
        }
    }
}
