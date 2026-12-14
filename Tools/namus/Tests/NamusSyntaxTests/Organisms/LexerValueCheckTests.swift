import Testing
@testable import NamusSyntax

/// Value checks (spec 4.1): reported with the token's span, and reading goes on.
struct LexerValueCheckTests {
    @Test func aStringNotInNFCIsAValueCheckWithTheSpanOfTheWholeLiteral() throws {
        let text = "screen Menu() {\n  body {\n    Text(\"cafe\\u{301}\")\n  }\n}\n"
        let lexed = lexed(text)
        #expect(lexed.stop == nil)
        let check = try #require(lexed.valueChecks.first)
        #expect(lexed.valueChecks.count == 1)
        #expect(check.code == .notNormalized)
        #expect(check.rule == "4.4")
        guard case .span(let span)? = check.location else {
            Issue.record("N1004 has no span")
            return
        }
        #expect((span.line, span.column) == (3, 10))
        #expect(String(decoding: lexed.source.bytes[span.range], as: UTF8.self) == "\"cafe\\u{301}\"")
    }

    @Test(arguments: [
        ("\"cafe\u{301}\"", ["N1004@0..<8"]),
        ("\"\u{958}\"", ["N1004@0..<5"]),
        ("\"=\\u{338}\"", ["N1004@0..<10"]),
        ("\"e{x}\\u{301}\"", []),
        ("\"caf\u{E9}\"", []),
        ("\"\"\"\n  cafe\u{301}\n  \"\"\"", ["N1004@0..<18"]),
        ("// cafe\u{301}\nx", ["N1004@0..<9"]),
        ("/// \u{BC6}\u{BBE}\r\nx", ["N1004@0..<10"]),
        ("// caf\u{E9}\nx", [])
    ])
    func commentsAndStringValuesAreHeldToNFC(text: String, checks: [String]) {
        let lexed = lexed(text)
        #expect(lexed.stop == nil)
        #expect(lexed.valueChecks.map(written) == checks)
    }

    @Test func foundIsTheLiteralForAStringAndAbsentForACommentWhichIsNoToken() {
        #expect(lexed("\"e\u{301}\"").valueChecks.map(\.found) == ["\"e\u{301}\""])
        #expect(lexed("// e\u{301}\nx").valueChecks.map(\.found) == [nil])
    }

    @Test func aNameOfFortyEightCharactersIsAllowed() {
        #expect(lexed(String(repeating: "a", count: 48)).valueChecks.isEmpty)
    }

    @Test func aLongerNameIsAValueCheckAndReadingGoesOn() {
        let lexed = lexed(String(repeating: "a", count: 49) + " ;")
        #expect(lexed.valueChecks.map(written) == ["N1008@0..<49"])
        #expect(lexed.stop.map(written) == "N1007@50..<51")
    }

    @Test(arguments: [
        ("9007199254740992", false),
        ("9007199254740993", true),
        ("90071992547409920", true),
        ("123456789012345678.0", true),
        ("12345678901234567.8", false),
        ("1.12345678", false),
        ("1.123456789", true),
        ("9999h", false),
        ("10000h", true),
        ("599999m", false),
        ("600000m", true),
        ("35999999s", false),
        ("36000000s", true),
        ("1000000000000s", true)
    ])
    func numbersBeyondACeiling(text: String, isBeyond: Bool) {
        let lexed = lexed(text)
        #expect(lexed.stop == nil)
        #expect(lexed.valueChecks.map(written) == (isBeyond ? ["N1021@0..<\(text.utf8.count)"] : []))
    }

    @Test func aCompilerReportsTheStopAloneWhenThereIsOne() {
        #expect(lexed(String(repeating: "a", count: 49) + " ;").diagnostics.map(written) == ["N1007@50..<51"])
        #expect(lexed(String(repeating: "a", count: 49)).diagnostics.map(written) == ["N1008@0..<49"])
    }
}
