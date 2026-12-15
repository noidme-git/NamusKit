import NamusFormat
import NamusSyntax
import Testing

/// `namus fmt --check` (spec 6.1, 6.12): N1050 at the first line where a file and its canonical form differ, its span
/// the line's text without its line end; the file's first error when it has no canonical form.
struct FormatCheckTests {
    @Test(arguments: [
        ("screen A() {}\n", nil),
        ("screen A() {\r\n}\r\n", [0, 12, 1, 1]),
        ("screen A() {}", [0, 13, 1, 1]),
        ("screen A() {}\n\n", [14, 14, 2, 1]),
        ("screen A() {\n  title: \"Café\"\n\n\n  Text(\"a\")\n}\n", [31, 31, 4, 1]),
        ("screen A() {\n  title: \"Café\"   \n}\n", [13, 32, 2, 1])
    ] as [(String, [Int]?)])
    func n1050SpansTheFirstLineThatDiffers(written: String, span: [Int]?) throws {
        let found = CanonicalFormat.check(SourceFile(path: "A.nms", text: written))
        guard let span else {
            #expect(found == nil)
            return
        }
        let diagnostic = try #require(found)
        #expect(diagnostic.code == .notFormatted)
        #expect(diagnostic.code.description == "N1050")
        #expect(diagnostic.rule == "6.1")
        #expect(diagnostic.file == "A.nms")
        guard case .span(let location)? = diagnostic.location else {
            Issue.record("N1050 has no span")
            return
        }
        #expect([location.start, location.end, location.line, location.column] == span)
    }

    @Test func aFileWithAnErrorIsCheckedAsItsFirstError() throws {
        let written = SourceFile(path: "A.nms", text: "screen A( ) {\n  state x integer\n}\n")
        let error = try #require(Parser.parse(written).firstError)
        #expect(error.code == .unexpectedToken)
        #expect(CanonicalFormat.check(written) == error)
        #expect(CanonicalFormat.format(written) == .refused(error))
    }
}
