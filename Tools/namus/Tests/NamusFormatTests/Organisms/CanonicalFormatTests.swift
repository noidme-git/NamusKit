import NamusFormat
import NamusSyntax
import Testing

/// The rules of chapter 6 beyond the format vectors, one case each: a file as written, and its canonical form.
struct CanonicalFormatTests {
    /// A file as written, and its canonical form.
    struct Case: Sendable, CustomStringConvertible {
        /// The rule the case shows.
        let description: String
        /// The file as written.
        let written: String
        /// Its canonical form.
        let canonical: String
    }

    @Test(arguments: layoutCases + orderCases + emptyMapCases)
    func aRuleOfChapterSix(_ rule: Case) {
        #expect(Self.formatted(rule.written) == rule.canonical)
        #expect(Self.formatted(rule.canonical) == rule.canonical)
        #expect(CanonicalFormat.check(SourceFile(path: "A.nms", text: rule.canonical)) == nil)
    }

    @Test func theWholeFilesAmongTheExamplesOfChapterFiveAreInTheCanonicalFormat() throws {
        // Most examples of chapter 5 are parts of a file, or counter-examples; those that read as a whole file
        // with no error are written in the canonical format.
        let sections = [
            "5.2 Files", "5.3 Declarations", "5.4 Members", "5.5 Parameters and types", "5.6 Views", "5.7 Actions",
            "5.8 Functions and control flow", "5.9 Expressions", "5.10 Clauses, prompts, generated code and tests"
        ]
        let files = try sections.flatMap { try FormatCorpus.codeBlocks(in: $0) }.filter { block in
            Parser.parse(SourceFile(path: "A.nms", text: block)).firstError == nil
        }
        #expect(files.count >= 3)
        for file in files {
            #expect(Self.formatted(file) == file)
        }
    }

    @Test func theCounterExampleOf6Point8IsRefusedWithN1035() throws {
        let written = """
            func total(price: money, count: integer) -> money {
              return money(price.amount * // per item
                count, price.currency)
            }

            """
        guard case .refused(let error) = CanonicalFormat.format(SourceFile(path: "A.nms", text: written)) else {
            Issue.record("The file was formatted")
            return
        }
        #expect(error.code == .misplacedComment)
        guard case .span(let span)? = error.location else { return }
        #expect([span.line, span.column] == [2, 31])
    }

    @Test func aClauseThatEndsWithAnOperatorKeepsItsMeaningWhenMembersAreOrdered() {
        // A phrase may end with a comparison operator (5.10), after which no NEWLINE comes (4.7), so such a clause
        // can only stand last in its block. 6.7 orders `never` before `instructions`, and the next line is then read
        // as more operands of the phrase: no layout keeps both 6.7's order and the tree (FP2). A spec question.
        let written = "prompt summary() -> string plain {\n  instructions \"Write one line.\"\n  never length <=\n}\n"
        let once = Self.formatted(written)
        withKnownIssue("6.7 orders a clause that ends with an operator before another member") {
            let before = FileMeaning(SourceFile(path: "A.nms", text: written))
            #expect(before.treeDifference(from: FileMeaning(SourceFile(path: "A.nms", text: once))) == nil)
            #expect(Self.formatted(once) == once)
        }
    }

    /// The canonical form of `text`, or the refusal's code and message.
    static func formatted(_ text: String) -> String {
        switch CanonicalFormat.format(SourceFile(path: "A.nms", text: text)) {
        case .formatted(let bytes): String(decoding: bytes, as: UTF8.self)
        case .refused(let error): "refused: \(error.code) \(error.message)"
        }
    }
}
