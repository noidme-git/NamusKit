import Testing
@testable import NamusSyntax

/// Tokens by the longest match (spec 4.6, 4.12) and the NEWLINE rule (4.7).
struct LexerTokenTests {
    @Test func tokensNeedWhiteSpaceOnlyWhereTheLongestMatchWouldJoinThem() {
        #expect(tokens("a+b") == ["name a", "+", "name b", "EOF"])
        #expect(tokens("ab") == ["name ab", "EOF"])
    }

    @Test func theLongestPunctuatorWins() {
        #expect(tokens("a...b => c -> d ?? e <= f >= g != h == i && j || k") == [
            "name a", "...", "name b", "=>", "name c", "->", "name d", "??", "name e", "<=", "name f", ">=",
            "name g", "!=", "name h", "==", "name i", "&&", "name j", "||", "name k", "EOF"
        ])
    }

    @Test func twoClosingAngleBracketsAreTwoTokens() {
        #expect(tokens("list<list<integer>>") == [
            "name list", "<", "name list", "<", "name integer", ">", ">", "EOF"
        ])
    }

    @Test func literalsHaveTheirKinds() {
        #expect(tokens("0 42 0.5 499.00 0s 90s 2m 1h") == [
            "integer 0", "integer 42", "decimal 0.5", "decimal 499.00", "duration 0s", "duration 90s",
            "duration 2m", "duration 1h", "EOF"
        ])
    }

    @Test func aRangeIsThreeTokens() {
        #expect(tokens("1...20") == ["integer 1", "...", "integer 20", "EOF"])
    }

    @Test func theWildcardIsAnUnderscoreThatTouchesNothing() {
        #expect(tokens("case _ =>") == ["name case", "_", "=>", "EOF"])
    }

    @Test func aLineEndAfterAStatementEndIsANewline() {
        #expect(tokens("x = 1\ny = 2\n") == [
            "name x", "=", "integer 1", "NEWLINE", "name y", "=", "integer 2", "NEWLINE", "EOF"
        ])
    }

    @Test func noNewlineInsideParenthesesOrSquareBrackets() {
        #expect(tokens("f(\n1\n)\n") == ["name f", "(", "integer 1", ")", "NEWLINE", "EOF"])
        #expect(tokens("[\n1,\n2\n]\n") == ["[", "integer 1", ",", "integer 2", "]", "NEWLINE", "EOF"])
    }

    @Test func aNewlineInsideBraces() {
        #expect(tokens("{\na\n}\n") == ["{", "name a", "NEWLINE", "}", "NEWLINE", "EOF"])
    }

    @Test func noNewlineAfterAnOperator() {
        #expect(tokens("1 +\n2\n") == ["integer 1", "+", "integer 2", "NEWLINE", "EOF"])
    }

    @Test func noNewlineAfterAHardKeywordThatNeedsMore() {
        #expect(tokens("for x in\nxs {\n}\n") == [
            "name for", "name x", "name in", "name xs", "{", "}", "NEWLINE", "EOF"
        ])
    }

    @Test func aMemberNamedLikeAKeywordEndsALine() {
        #expect(tokens("m = .in\n") == ["name m", "=", ".", "name in", "NEWLINE", "EOF"])
        #expect(tokens("return\n") == ["name return", "NEWLINE", "EOF"])
    }

    @Test func aQuestionMarkAndAnUnderscoreEndALine() {
        #expect(tokens("a?\n_\n") == ["name a", "?", "NEWLINE", "_", "NEWLINE", "EOF"])
    }

    @Test func blankLinesAndCommentsAddNoNewline() {
        #expect(tokens("a\n\n// note\n\nb // more\n") == ["name a", "NEWLINE", "name b", "NEWLINE", "EOF"])
    }

    @Test func aNewlineTokenHoldsItsLineTerminator() {
        let lexed = lexed("a\r\nb\n")
        #expect(lexed.tokens.map(\.range) == [0..<1, 1..<3, 3..<4, 4..<5, 5..<5])
    }

    @Test func ignoredTextIsTheNextTokensLeadingTrivia() {
        let lexed = lexed("a  // c\n  b")
        #expect(lexed.tokens.map(\.leadingTrivia) == [
            [],
            [Trivia(kind: .whitespace, range: 1..<3), Trivia(kind: .lineComment, range: 3..<7)],
            [Trivia(kind: .whitespace, range: 8..<10)],
            []
        ])
    }

    @Test func aDocCommentHasItsOwnKind() {
        let lexed = lexed("/// A note.\na")
        #expect(lexed.tokens.first?.leadingTrivia == [
            Trivia(kind: .docComment, range: 0..<11), Trivia(kind: .lineTerminator, range: 11..<12)
        ])
    }

    @Test func tokensPrintTheFileBack() {
        let text = "screen Sum() {\r\n  // total\n  state total: integer plain = 1 +\n    2 ;\n}"
        #expect(printed(lexed(text)) == Array(text.utf8))
    }

    @Test func invisibleCharactersWritingNeedsStandRawInAString() {
        #expect(firstError("x = \"a\u{200D}b \u{2764}\u{FE0F} \u{1F3F4}\u{E0067}\u{E0062}\u{E007F}\"") == nil)
    }

    @Test func aValidStringHoldsEscapesAndInterpolations() {
        #expect(firstError(#""\" \\ \{ \n \t \u{1F600} \u{41} {count} {product.title} {lines[0].title} } \{""#)
            == nil)
    }

    @Test func aBlockStringIsOneTokenAndEndsAStatement() {
        #expect(tokens("x = \"\"\"\n  a\n  b\n  \"\"\"\n") == [
            "name x", "=", "block \"\"\"\n  a\n  b\n  \"\"\"", "NEWLINE", "EOF"
        ])
    }

    @Test func theRestOfABlockStringsClosingLineIsReadAsTokens() {
        #expect(tokens("\"\"\"\n  a\n  \"\"\" + 1") == ["block \"\"\"\n  a\n  \"\"\"", "+", "integer 1", "EOF"])
    }

    @Test func spacesAndATabMayFollowTheOpeningOfABlockString() {
        #expect(firstError("\"\"\" \t\n  a\n\n  \"\"\"") == nil)
    }

    @Test func aGeneratedCodeHashIsOneToken() {
        let digits = String(repeating: "0123456789abcdef", count: 4)
        #expect(tokens("gen @sha256:\(digits) {}") == ["name gen", "hash @sha256:\(digits)", "{", "}", "EOF"])
    }

    @Test func sixtyFourBracketsMayBeOpen() {
        let text = String(repeating: "(", count: 64) + String(repeating: ")", count: 64)
        #expect(firstError(text) == nil)
    }
}

/// The first lexical error: its code and span (spec 4.14), and where the lexer stops (4.6).
struct LexerErrorTests {
    @Test(arguments: [
        ("a;", "N1007@1..<2"),
        ("'a'", "N1007@0..<1"),
        ("a & b", "N1007@2..<3"),
        ("a | b", "N1007@2..<3"),
        ("#", "N1007@0..<1"),
        ("`", "N1007@0..<1"),
        ("~", "N1007@0..<1"),
        ("^", "N1007@0..<1"),
        ("\\", "N1007@0..<1"),
        ("a?.b", "N1017@1..<3"),
        ("a++", "N1017@1..<3"),
        ("a--", "N1017@1..<3"),
        ("a += 1", "N1017@2..<4"),
        ("a -= 1", "N1017@2..<4"),
        ("a *= 1", "N1017@2..<4"),
        ("a /= 1", "N1017@2..<4"),
        ("a %= 1", "N1017@2..<4"),
        ("a === b", "N1017@2..<5"),
        ("a !== b", "N1017@2..<5"),
        ("1..2", "N1017@1..<3")
    ])
    func refusedCharactersAndSequences(text: String, error: String) {
        #expect(firstError(text) == error)
    }

    @Test(arguments: [
        ("x = 007", "N1009@4..<7"),
        (".5", "N1009@0..<2"),
        ("1_000", "N1009@0..<5"),
        ("1.", "N1009@0..<2"),
        ("1.5.2", "N1009@0..<5"),
        ("5.x", "N1009@0..<3"),
        ("a.5", "N1009@1..<3"),
        ("5d", "N1010@1..<2"),
        ("1e5", "N1010@1..<3"),
        ("0x1F", "N1010@1..<4"),
        ("1.5s", "N1010@3..<4"),
        ("500ms", "N1010@3..<5")
    ])
    func malformedNumbersTakeTheFirstRowOfTheTable(text: String, error: String) {
        #expect(firstError(text) == error)
    }

    @Test(arguments: [
        ("state unit_price", "N1019@10..<11"),
        ("_x", "N1019@0..<1"),
        ("x_", "N1019@1..<2"),
        ("a__b", "N1019@1..<2"),
        ("_1", "N1019@0..<1")
    ])
    func anUnderscoreThatTouchesALetterOrDigit(text: String, error: String) {
        #expect(firstError(text) == error)
    }

    @Test func theLexerStopsAtTheStartOfTheNameThatHoldsAnUnderscore() {
        let lexed = lexed("state count = 1 unit_price")
        #expect(lexed.stop?.offset == 16)
        #expect(lexed.stop?.detectionPoint == 20)
        #expect(tokens("state count = 1 unit_price") == [
            "name state", "name count", "=", "integer 1", "unread unit_price", "EOF"
        ])
    }

    @Test(arguments: [
        ("\u{915}\u{940}", "N1005@0..<3"),
        ("x \u{E9}", "N1005@2..<4"),
        ("a\u{0}b", "N1003@1..<2"),
        ("\u{FEFF}a", "N1003@0..<3"),
        ("a\u{2028}b", "N1003@1..<4"),
        ("a\u{7F}", "N1003@1..<2"),
        ("a\u{85}", "N1003@1..<3"),
        ("a\u{200B}b", "N1003@1..<4"),
        ("a\rb", "N1003@1..<2")
    ])
    func charactersOutsideStringsAndComments(text: String, error: String) {
        #expect(firstError(text) == error)
    }

    @Test func aCommentHoldsNoInvisibleCharacter() {
        let lexed = lexed("x\n// a\u{200D}b\n")
        #expect(lexed.stop.map(written) == "N1003@6..<9")
        #expect(lexed.stop?.offset == 2)
    }

    @Test(arguments: [
        ("\"\u{202E}\"", "N1003@1..<4"),
        ("\"a\u{AD}b\"", "N1003@2..<4"),
        ("\"a\rb\"", "N1003@2..<3")
    ])
    func refusedCharactersInAString(text: String, error: String) {
        #expect(firstError(text) == error)
    }

    @Test(arguments: [
        (#""a\qb""#, "N1012@2..<4"),
        ("\"a\\", "N1012@2..<3"),
        (#""\u{110000}""#, "N1012@1..<3"),
        (#""\u{D800}""#, "N1012@1..<3"),
        (#""\u{}""#, "N1012@1..<3"),
        (#""\u{1234567}""#, "N1012@1..<3"),
        (#""\u{41""#, "N1012@1..<3"),
        ("\"a\tb\"", "N1012@2..<3"),
        ("\"abc\n", "N1011@0..<1"),
        ("\"abc", "N1011@0..<1"),
        ("\"a\\\"\n", "N1011@0..<1"),
        (#""Use {} here""#, "N1013@5..<6"),
        (#""{for}""#, "N1013@1..<2"),
        (#""{class}""#, "N1013@1..<2"),
        (#""{lines[01]}""#, "N1013@1..<2"),
        (#""{Count}""#, "N1013@1..<2"),
        (#""{unit_price}""#, "N1013@1..<2")
    ])
    func stringErrors(text: String, error: String) {
        #expect(firstError(text) == error)
    }

    @Test func aNumberRunWithAnUnknownUnitStopsAtTheRunNotAtTheUnit() {
        let lexed = lexed("x = 5d")
        #expect(lexed.stop.map(written) == "N1010@5..<6")
        #expect(lexed.stop?.offset == 4)
        #expect(lexed.stop?.detectionPoint == 5)
        #expect(tokens("x = 5d") == ["name x", "=", "unread 5d", "EOF"])
    }

    @Test func anUnterminatedStringIsFoundAtTheEndOfItsLine() {
        let lexed = lexed("x = \"abc\ny")
        #expect(lexed.stop?.offset == 4)
        #expect(lexed.stop?.detectionPoint == 8)
    }

    @Test(arguments: [
        ("\"\"\"a\n\"\"\"", "N1014@0..<3"),
        ("\"\"\"\"", "N1014@0..<3"),
        ("\"\"\"\nabc", "N1011@0..<3"),
        ("\"\"\"\n  a\"\"\" b\n  \"\"\"", "N1014@7..<10"),
        ("\"\"\"\n  a\tb\n  \"\"\"", "N1012@7..<8"),
        ("\"\"\"\n  a \n  \"\"\"", "N1014@7..<8"),
        ("\"\"\"\n a\n  \"\"\"", "N1014@4..<6"),
        ("\"\"\"\n a\n  b\tc\n  \"\"\"", "N1014@4..<6"),
        ("\"\"\"\n\\q\n  \"\"\"", "N1012@4..<6"),
        ("\"\"\"\n  a\\q\n", "N1012@7..<9")
    ])
    func blockStringErrors(text: String, error: String) {
        #expect(firstError(text) == error)
    }

    @Test(arguments: [
        ("@md5 {", "N1020@0..<4"),
        ("@sha256:" + String(repeating: "A", count: 64), "N1020@0..<72"),
        ("@sha256:" + String(repeating: "a", count: 63), "N1020@0..<71"),
        ("@sha256:" + String(repeating: "a", count: 65), "N1020@0..<73"),
        ("@", "N1020@0..<1")
    ])
    func badGeneratedCodeHashes(text: String, error: String) {
        #expect(firstError(text) == error)
    }

    @Test func theSixtyFifthOpenBracketIsTooDeep() {
        #expect(firstError(String(repeating: "(", count: 65)) == "N1018@64..<65")
    }

    @Test(arguments: [(")", "N1023@0..<1"), ("(]", "N1023@1..<2"), ("{)", "N1023@1..<2")])
    func aClosingBracketThatNothingOpenMatches(text: String, error: String) {
        #expect(firstError(text) == error)
    }

    @Test func aBracketStillOpenIsFoundAtTheEndOfTheFile() {
        let lexed = lexed("f({}\n")
        #expect(lexed.stop.map(written) == "N1022@1..<2")
        #expect(lexed.stop?.offset == 5)
        #expect(lexed.stop?.detectionPoint == 5)
        #expect(tokens("f({}\n") == ["name f", "(", "{", "}", "EOF"])
    }

    @Test func aFileThatIsNotUTF8IsRefusedBeforeAnyToken() {
        let lexed = Lexer.lex(SourceFile(path: "Test.nms", bytes: [0x61, 0x20, 0xFF, 0x62]))
        #expect(lexed.stop.map(written) == "N1001@2..<3")
        #expect(lexed.stop?.offset == 0)
        #expect(lexed.tokens.map(\.kind) == [.unread, .endOfFile])
    }

    @Test func theSizeIsCheckedBeforeTheEncoding() {
        let bytes = [0xFF] + [UInt8](repeating: 0x61, count: 65_536)
        let lexed = Lexer.lex(SourceFile(path: "Test.nms", bytes: bytes))
        #expect(lexed.stop.map(written) == "N1002@65536..<65537")
        #expect(lexed.stop?.offset == 0)
    }

    @Test func aFileOfTheLargestSizeIsRead() {
        let lexed = Lexer.lex(SourceFile(path: "Test.nms", bytes: [UInt8](repeating: 0x61, count: 65_536)))
        #expect(lexed.stop == nil)
    }

    @Test func theTextFromTheStopPointIsOneUnreadToken() {
        let text = "x = 1 ; y\n"
        let lexed = lexed(text)
        #expect(tokens(text) == ["name x", "=", "integer 1", "unread ; y\n", "EOF"])
        #expect(lexed.tokens.dropFirst(3).first?.leadingTrivia == [Trivia(kind: .whitespace, range: 5..<6)])
        #expect(printed(lexed) == Array(text.utf8))
    }

    @Test func theErrorNamesTheFileAndTheRule() throws {
        let stop = try #require(lexed("a;").stop)
        #expect(stop.error.file == "Test.nms")
        #expect(stop.error.rule == "4.12")
        #expect(stop.error.severity == .error)
        #expect(stop.error.found == ";")
    }
}

/// Value checks (spec 4.1): reported with the token's span, and reading goes on.
struct LexerValueCheckTests {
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
