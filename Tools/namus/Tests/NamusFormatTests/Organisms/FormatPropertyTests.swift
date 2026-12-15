import Foundation
import NamusFormat
import NamusSyntax
import NamusTestSupport
import Testing

/// The four properties of 6.1 over every source file of the conformance corpus and of the examples that reads with no
/// error, and over files that nest or run as far as the lexical limits let them.
struct FormatPropertyTests {
    /// Every `.nms` file of the corpus's vectors and of the examples that reads with no lexical or syntax error.
    static let corpus = FormatCorpus.cleanSourceFiles(under: "vectors")
        + FormatCorpus.cleanSourceFiles(under: "examples")

    @Test func theCorpusHoldsTheVectorsAndTheExamples() {
        #expect(Self.corpus.count > 300)
        #expect(Self.corpus.filter { $0.path.hasPrefix("examples/") }.count >= 4)
    }

    @Test func fp1FormattingTwiceGivesWhatFormattingOnceGave() {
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

    @Test func fp2TheSyntaxTreeIsKeptApartFromTheChangesOf6Point2() {
        for file in Self.corpus {
            guard let once = Self.formatted(file) else { continue }
            let canonical = FileMeaning(SourceFile(path: file.path, bytes: once))
            let difference = FileMeaning(file).treeDifference(from: canonical)
            #expect(difference == nil, "\(file.path): \(difference ?? "")")
        }
    }

    @Test func fp3SpacingAFileAnotherWayPrintsTheSameBytes() {
        // Two files with equal Parse results print the same bytes. Each file is written again with other white
        // space, line ends and line breaks, which keeps its tokens, comments and blank lines.
        var random = SeededRandom(seed: 61)
        for file in Self.corpus {
            guard let once = Self.formatted(file) else { continue }
            for _ in 0..<2 {
                let respaced = SourceVariations.respaced(file, using: &random)
                let rewrapped = SourceVariations.rewrapped(respaced, using: &random)
                guard rewrapped.bytes.count <= Lexer.maximumFileBytes else { continue }
                #expect(Self.formatted(respaced) == once, "\(file.path), seed 61, respaced")
                #expect(Self.formatted(rewrapped) == once, "\(file.path), seed 61, rewrapped")
            }
        }
    }

    @Test func fp4EveryCommentIsKeptOnceWithItsTextWhereItStands() {
        for file in Self.corpus {
            guard let once = Self.formatted(file) else { continue }
            let canonical = FileMeaning(SourceFile(path: file.path, bytes: once))
            let difference = FileMeaning(file).commentDifference(from: canonical)
            #expect(difference == nil, "\(file.path): \(difference ?? "")")
        }
    }

    @Test func aCommentWhereverTheParserTakesOneIsPrintedOnceWhereItStands() {
        // Comments put at the ends of lines and on lines of their own across the corpus: wherever the parser finds
        // no N1035, the formatter places the comment (6.8), keeps it once where it stands, and prints a file that
        // formats the same again, however it is spaced.
        var random = SeededRandom(seed: 67)
        var placed = 0
        for file in Self.corpus {
            for _ in 0..<3 {
                let commented = SourceVariations.commented(file, using: &random)
                guard commented.bytes.count <= Lexer.maximumFileBytes / 2,
                      Parser.parse(commented).firstError == nil else { continue }
                placed += 1
                guard let once = Self.formatted(commented) else {
                    Issue.record("\(file.path), seed 67: refused \(String(decoding: commented.bytes, as: UTF8.self))")
                    return
                }
                let canonical = SourceFile(path: file.path, bytes: once)
                let difference = FileMeaning(commented).difference(from: FileMeaning(canonical))
                #expect(difference == nil, "\(file.path), seed 67: \(difference ?? "")")
                #expect(Self.formatted(canonical) == once, "\(file.path), seed 67")
                let respaced = SourceVariations.respaced(commented, using: &random)
                #expect(Self.formatted(respaced) == once, "\(file.path), seed 67")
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
    func aChainAsLongAsTheSizeLimitFormatsOrIsRefusedForItsSize(chain: Chain) {
        // A file as large as a file may be (4.13) is formatted to the end. Its canonical form fits in a source file
        // and is its own canonical form; when that form wouldn't fit (a chain of calls breaks every `()`), the file
        // is refused with N1054.
        let largest = chain.file(upTo: Lexer.maximumFileBytes)
        switch CanonicalFormat.format(largest) {
        case .formatted(let once):
            #expect(once.count <= Lexer.maximumFileBytes, "\(chain)")
            #expect(Self.formatted(SourceFile(path: "A.nms", bytes: once)) == once, "\(chain)")
        case .refused(let error):
            #expect(error.code.description == "N1054" && error.rule == "4.13", "\(chain): \(error.message)")
        }
        // A smaller file, so that its canonical form, which may be longer, is under the limit.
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

    /// The canonical form of `file`, or nil when it is refused.
    static func formatted(_ file: SourceFile) -> [UInt8]? {
        if case .formatted(let bytes) = CanonicalFormat.format(file) { bytes } else { nil }
    }
}
