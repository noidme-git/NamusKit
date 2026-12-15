import Foundation
import Testing
@testable import NamusSyntax

/// The text form (spec 7.9), the JSON form (7.10) and the order of a list of diagnostics (7.4).
struct DiagnosticOutputTests {
    /// A span with made-up offsets, at `line` and `column`.
    private func span(_ start: Int, _ end: Int, line: Int = 1, column: Int = 1) -> Diagnostic.Location {
        .span(SourceSpan(start: start, end: end, line: line, column: column))
    }

    private func diagnostic(
        _ file: String, _ location: Diagnostic.Location?, _ code: DiagnosticCode = .forbiddenCharacter,
        message: String = "M"
    ) -> Diagnostic {
        Diagnostic(code, file: file, at: location, rule: "4.2", message: message)
    }

    @Test func aDiagnosticInASourceFileIsOneLineAsTheSpecShowsIt() throws {
        let expected = try #require(Specification.codeBlocks(in: "7.9 Text output").first)
        let diagnostic = Diagnostic(
            DiagnosticCode(1036, "missingLineBreak"), file: "screens/Product.nms",
            at: span(200, 201, line: 12, column: 5), rule: "5.12",
            message: "Two members on one line. Put each on its own line."
        )
        #expect(Diagnostic.text(of: [diagnostic]) == expected + "\n")
    }

    @Test func aDiagnosticInAJSONFileWritesItsPointerAfterAHash() throws {
        let expected = try #require(Specification.codeBlocks(in: "7.9 Text output").last)
        let diagnostic = Diagnostic(
            DiagnosticCode(404, "textNeedsWords"), file: "screens/product.namus.json",
            at: .pointer("/body/slots/loaded"), rule: "0.1 §14", message: "Text takes words: ..."
        )
        #expect(Diagnostic.text(of: [diagnostic]) == expected + "\n")
    }

    @Test func eachRelatedPlaceFollowsOnALineOfItsOwn() {
        let diagnostic = Diagnostic(
            DiagnosticCode(318, "duplicateName"), file: "screens/Product.nms", at: span(90, 94, line: 9, column: 3),
            rule: "8.3", related: [Diagnostic.Related(
                file: "screens/Product.nms", location: span(40, 44, line: 4, column: 3), note: "first declared here"
            )],
            message: "Two declarations are named Card."
        )
        #expect(Diagnostic.text(of: [diagnostic]) == """
            screens/Product.nms:9:3: error N0318 duplicateName: Two declarations are named Card.
              screens/Product.nms:4:3: note: first declared here

            """)
    }

    @Test func aDiagnosticAboutAWholeFileHasNoLocation() {
        let diagnostic = Diagnostic(DiagnosticCode(201, "missingManifest"), file: "Home.nms", at: nil, rule: "8.3",
                                    message: "The project has no manifest.")
        let expected = "Home.nms: error N0201 missingManifest: The project has no manifest.\n"
        #expect(Diagnostic.text(of: [diagnostic]) == expected)
    }

    @Test func aLineOfTheTextFormHoldsNoCharacterATerminalActsOn() {
        // A path and a message may hold any character. An escape, a line end or a bidi character would change
        // what the terminal shows, so each is written as its code point.
        let diagnostic = Diagnostic(
            DiagnosticCode(318, "duplicateName"), file: "screens/\u{1B}[2KHome.nms",
            at: span(90, 94, line: 9, column: 3), rule: "8.3",
            related: [Diagnostic.Related(
                file: "screens/Card\u{202E}.nms", location: span(40, 44, line: 4, column: 3), note: "first\ndeclared"
            )],
            message: "Two declarations\r are named\u{85} Card.\u{2029}"
        )
        #expect(Diagnostic.text(of: [diagnostic]) == """
            screens/U+001B[2KHome.nms:9:3: error N0318 duplicateName: Two declarationsU+000D are namedU+0085 Card.U+2029
              screens/CardU+202E.nms:4:3: note: firstU+000Adeclared

            """)
    }

    @Test func theJSONFormIsTheSpecsExample() throws {
        let expected = try #require(Specification.codeBlocks(in: "7.10 JSON output").first)
        let diagnostic = Diagnostic(
            DiagnosticCode(407, "unknownName"), file: "Counter.nms", at: span(82, 87, line: 5, column: 13),
            rule: "8.4.2", found: "cuont", candidates: ["count", "env", "app", "settings"],
            message: "Nothing is named 'cuont' here. The nearest name is count."
        )
        #expect(Diagnostic.json(of: [diagnostic]) == expected + "\n")
    }

    @Test func theJSONFormWritesEveryFieldThatIsPresent() {
        let diagnostic = Diagnostic(
            .forbiddenCharacter, .warning, file: "a.nms", at: span(1, 2, line: 1, column: 2), rule: "4.2",
            found: "x",
            related: [Diagnostic.Related(file: "a.nms", location: .pointer("/a~1b"), note: "here")],
            fix: Diagnostic.Fix(edits: [Diagnostic.Fix.Edit(span: SourceSpan(start: 1, end: 2, line: 1, column: 2),
                                                            text: "y")]),
            message: "Say \"\u{E9}\" \\ \u{1F}."
        )
        #expect(Diagnostic.json(of: [diagnostic]) == """
            {
              "diagnostics": [
                {
                  "code": "N1003",
                  "name": "forbiddenCharacter",
                  "severity": "warning",
                  "file": "a.nms",
                  "span": { "start": 1, "end": 2, "line": 1, "column": 2 },
                  "rule": "4.2",
                  "found": "x",
                  "related": [
                    { "file": "a.nms", "pointer": "/a~1b", "note": "here" }
                  ],
                  "fix": { "edits": [{ "span": { "start": 1, "end": 2, "line": 1, "column": 2 }, "text": "y" }] },
                  "message": "Say \\"\u{E9}\\" \\\\ \\u001f."
                }
              ]
            }

            """)
    }

    @Test func theJSONFormEscapesEveryCharacterATerminalActsOnInEveryString() throws {
        // U+009B starts a terminal command, like ESC [; DEL, U+0085, the bidi override and isolate and the line
        // separator act on a terminal or reorder the line around them. A file name, a found text, a note or a
        // message may hold any of them, so each string writes them as escapes, which decode to the same text.
        let tricky = "screens/a\u{9B}2K\u{7F}\u{85}\u{202E}\u{2066}\u{2028}b.nms"
        let edit = Diagnostic.Fix.Edit(span: SourceSpan(start: 1, end: 2, line: 1, column: 2), text: tricky)
        let diagnostic = Diagnostic(
            .forbiddenCharacter, file: tricky, at: span(1, 2), rule: "4.2", found: tricky, candidates: [tricky],
            related: [Diagnostic.Related(file: tricky, location: .pointer("/" + tricky), note: tricky)],
            fix: Diagnostic.Fix(edits: [edit]), message: tricky
        )
        let json = Diagnostic.json(of: [diagnostic])

        let escaped = "screens/a\\u009b2K\\u007f\\u0085\\u202e\\u2066\\u2028b.nms"
        #expect(json.contains("\"file\": \"\(escaped)\""))
        let shown = json.unicodeScalars.filter { $0 != "\n" }
        #expect(shown.allSatisfy { $0.value >= 0x20 && !CharacterClasses.isForbidden($0.value) })
        let object = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: [[String: Any]]])
        let item = try #require(object["diagnostics"]?.first)
        #expect(item["file"] as? String == tricky)
        #expect(item["found"] as? String == tricky)
        #expect(item["candidates"] as? [String] == [tricky])
        #expect(item["message"] as? String == tricky)
        let related = try #require((item["related"] as? [[String: String]])?.first)
        #expect(related == ["file": tricky, "pointer": "/" + tricky, "note": tricky])
    }

    @Test func noDiagnosticsIsAnEmptyList() {
        #expect(Diagnostic.json(of: []) == "{\n  \"diagnostics\": []\n}\n")
        #expect(Diagnostic.text(of: []) == "")
    }

    @Test func aListIsOrderedByFileThenPlaceThenCodeThenMessage() {
        let diagnostics = [
            diagnostic("b.nms", span(10, 11)),
            diagnostic("a.nms", span(20, 21), .unknownCharacter),
            diagnostic("a.nms", span(5, 6), .badEscape),
            diagnostic("a.nms", span(5, 6), message: "zzz"),
            diagnostic("a.nms", span(5, 6), message: "aaa"),
            diagnostic("a.nms", nil)
        ]
        #expect(Diagnostic.text(of: diagnostics).split(separator: "\n").map { $0.prefix(26) } == [
            "a.nms: error N1003 forbidd",
            "a.nms:1:1: error N1003 for",
            "a.nms:1:1: error N1003 for",
            "a.nms:1:1: error N1012 bad",
            "a.nms:1:1: error N1007 unk",
            "b.nms:1:1: error N1003 for"
        ])
        #expect(Diagnostic.text(of: diagnostics).split(separator: "\n").dropFirst().first?.hasSuffix("aaa") == true)
    }

    @Test func pointersAreInDocumentOrder() {
        let pointers = ["/children/10", "/children/2", "/body/slots", "/body", "", "/a~1b"]
        let ordered = Diagnostic.text(of: pointers.map { diagnostic("a.json", .pointer($0)) })
            .split(separator: "\n").map { $0.split(separator: ":")[0] }
        #expect(ordered == ["a.json#", "a.json#/a~1b", "a.json#/body", "a.json#/body/slots", "a.json#/children/2",
                            "a.json#/children/10"])
    }

    @Test func pathsAreInCodePointOrder() {
        // "Z" (U+005A) comes before "a" (U+0061), and "é" (U+00E9) after both.
        let text = Diagnostic.text(of: ["\u{E9}.nms", "a.nms", "Z.nms"].map { diagnostic($0, nil) })
        #expect(text.split(separator: "\n").map { $0.split(separator: ":")[0] } == ["Z.nms", "a.nms", "\u{E9}.nms"])
    }

    @Test func foundKeepsItsFirstSixtyFourScalarsAndListsKeepEight() {
        let related = (0..<9).reversed().map {
            Diagnostic.Related(file: "a.nms", location: span($0, $0 + 1), note: "note \($0)")
        }
        let diagnostic = Diagnostic(
            .forbiddenCharacter, file: "a.nms", at: nil, rule: "4.2", found: String(repeating: "\u{E9}", count: 70),
            candidates: (0..<9).map { "name\($0)" }, related: related, message: "M"
        )
        #expect(diagnostic.found?.unicodeScalars.count == 64)
        #expect(diagnostic.candidates == (0..<8).map { "name\($0)" })
        #expect(diagnostic.related.map(\.note) == (0..<8).map { "note \($0)" })
    }

    @Test func aFixsEditsAreOrderedByTheirStart() {
        let fix = Diagnostic.Fix(edits: [
            .init(span: SourceSpan(start: 9, end: 10, line: 1, column: 10), text: "b"),
            .init(span: SourceSpan(start: 2, end: 3, line: 1, column: 3), text: "a")
        ])
        #expect(fix.edits.map(\.text) == ["a", "b"])
    }
}
