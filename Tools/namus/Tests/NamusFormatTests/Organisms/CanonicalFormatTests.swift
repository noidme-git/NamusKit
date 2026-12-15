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

    @Test(arguments: layoutCases + blockCases + orderCases + emptyMapCases + commaCases)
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

    /// 6.6's list, read from the spec, is the order the formatter prints: the nine modifiers a runtime applies,
    /// written in reverse beside `fallback`, `id` and another name, print in the spec's order, then `fallback` and
    /// `id`, then the other name.
    @Test func modifiersPrintInTheOrderSixPointSixLists() throws {
        let applied = try FormatCorpus.appliedModifiers()
        #expect(applied.count == 9)
        let names = applied + ["fallback", "id", "badge"]
        func file(_ names: [String]) -> String {
            "screen A() {\n  Text(\"a\")" + names.map { "\n    .\($0)()" }.joined() + "\n}\n"
        }
        #expect(Self.formatted(file(names.reversed())) == file(names))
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

    @Test func aFileWhoseCanonicalFormWouldReadDifferentlyIsRefused() throws {
        // A phrase may end with a comparison operator (5.10), after which no NEWLINE comes (4.7), so such a clause
        // can only stand last in its block. 6.7 orders `never` before `instructions`, and printed in that order the
        // next line would read as more operands of the phrase: the block would hold one member, not two (FP2). The
        // formatter refuses the file rather than change it (spec question 11).
        let written = "prompt summary() -> string plain {\n  instructions \"Write one line.\"\n  never length <=\n}\n"
        let file = SourceFile(path: "A.nms", text: written)
        #expect(Parser.parse(file).firstError == nil)
        guard case .refused(let error) = CanonicalFormat.format(file) else {
            Issue.record("The file was formatted")
            return
        }
        #expect(error.code.description == "N1054")
        #expect(error.code.name == "notFormattable")
        #expect(error.rule == "6.1")
        // The span is the block whose items would change, from its `{` to its `}`.
        let span = try #require(error.location.flatMap { if case .span(let span) = $0 { span } else { nil } })
        #expect([span.line, span.column] == [1, 34])
        #expect(Array(file.bytes[span.range]) == Array(written.utf8.dropFirst(33).dropLast()))
        #expect(CanonicalFormat.check(file) == error)
    }

    @Test func aFileWhoseCanonicalFormWouldBeOverTheSizeLimitIsRefused() {
        // 6,500 statements at the start of their lines inside a function: 65,033 bytes, under the 65,536 a source
        // file may hold (4.13). Each is indented two spaces in the canonical form, which would then be 78,035 bytes
        // and wouldn't read (N1002), so the formatter refuses the file.
        let text = "func f() -> integer {\n" + String(repeating: "let a = 1\n", count: 6_500) + "return 1\n}\n"
        let file = SourceFile(path: "A.nms", text: text)
        #expect(text.utf8.count == 65_033)
        #expect(Parser.parse(file).firstError == nil)
        guard case .refused(let error) = CanonicalFormat.format(file) else {
            Issue.record("The file was formatted")
            return
        }
        #expect(error.code.description == "N1054")
        #expect(error.rule == "4.13")
        #expect(error.location == nil)
        #expect(error.message.contains("78,035 bytes"))
        #expect(error.message.contains("65,536"))
    }

    @Test func sortingImportsKeepsEachCommentWithItsItem() {
        // `// x` and `// y` both lead `import a` (6.8 rule 2), with the blank line between them kept. 6.10 sorts
        // `import a` first, so they then stand before the file's first item with a blank line inside them, and rule 1
        // reads `// x` as the file's header: it changes item, and FP4 fails. A spec question (13).
        let written = "import b \"acme/b\"\n// x\n\n// y\nimport a \"acme/a\"\n\nscreen A() {}\n"
        let once = Self.formatted(written)
        #expect(once == "// x\n\n// y\nimport a \"acme/a\"\nimport b \"acme/b\"\n\nscreen A() {}\n")
        withKnownIssue("6.10 can put a blank line inside the first import's comments, and 6.8 rule 1 makes a header") {
            let before = FileMeaning(SourceFile(path: "A.nms", text: written))
            #expect(before.commentDifference(from: FileMeaning(SourceFile(path: "A.nms", text: once))) == nil)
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
