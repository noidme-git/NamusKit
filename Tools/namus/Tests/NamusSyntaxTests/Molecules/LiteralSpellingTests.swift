import NamusTestSupport
import Testing
@testable import NamusSyntax

/// How the canonical format writes a literal and a comment (spec 6.9).
struct LiteralSpellingTests {
    /// The first token of `text`, and the bytes it was read from.
    private func token(_ text: String) -> (Token, [UInt8]) {
        let lexed = Lexer.lex(SourceFile(path: "Spelling.nms", text: text))
        return (lexed.tokens[0], lexed.source.bytes)
    }

    private func string(_ literal: String) -> String? {
        let (token, bytes) = token(literal)
        return LiteralSpelling.string(token, in: bytes)
    }

    private func blockLines(_ literal: String) -> [String]? {
        let (token, bytes) = token(literal)
        return LiteralSpelling.blockStringLines(token, in: bytes)
    }

    /// The value the reader gives a string literal with no interpolation, as code points: no NFC applied.
    private func readValue(_ literal: String) -> [UInt32]? {
        let (token, bytes) = token(literal)
        guard case .literal(_, let value) = StringLiteralReading.readString(in: bytes, at: token.range.lowerBound)
        else { return nil }
        return value.parts.flatMap { part -> [UInt32] in
            if case .text(let text) = part { return text.unicodeScalars.map(\.value) }
            return []
        }
    }

    private func duration(_ literal: String) -> String {
        let (token, bytes) = token(literal)
        return LiteralSpelling.duration(token, in: bytes)
    }

    @Test(arguments: [
        (#""caf\u{e9}""#, "\"caf\u{E9}\""),
        (#""cafe\u{301}""#, "\"caf\u{E9}\""),
        (#""\u{41}\u{42}C""#, "\"ABC\""),
        (#""\u{22}\u{5C}\u{7B}\u{A}\u{9}""#, #""\"\\\{\n\t""#),
        (#""\u{D} \u{0} \u{200F} \u{AD} \u{2028}""#, #""\u{d} \u{0} \u{200f} \u{ad} \u{2028}""#),
        (#""a{b.c[0]}d \{x}""#, #""a{b.c[0]}d \{x}""#)
    ])
    func aStringIsWrittenInNFCWithTheEscapesOfTheTable(written: String, canonical: String) {
        #expect(string(written) == canonical)
    }

    @Test func aJoinerOrAVariationSelectorKeepsTheFormItWasWrittenIn() {
        // A raw joiner inside a Devanagari conjunct stays raw; one written as an escape stays an escape, in lowercase.
        #expect(string("\"\u{915}\u{94D}\u{200D}\u{937}\"") == "\"\u{915}\u{94D}\u{200D}\u{937}\"")
        #expect(string(#""\u{915}\u{94D}\u{200D}\u{937}""#) == "\"\u{915}\u{94D}\\u{200d}\u{937}\"")
        #expect(string("\"\u{2764}\u{FE0F} \\u{2764}\\u{FE0F} \\u{200C}\u{200C}\"")
            == "\"\u{2764}\u{FE0F} \u{2764}\\u{fe0f} \\u{200c}\u{200C}\"")
    }

    @Test func aBlockStringIsItsValuesLines() {
        #expect(blockLines("\"\"\"\n  a\n\n  b\n  \"\"\"") == ["a", "", "b"])
        #expect(blockLines("\"\"\"\n  \"\"\"") == [])
        #expect(blockLines("\"\"\"\n  a\\n\n  \"\"\"") == ["a", ""])
        #expect(blockLines("\"\"\"\n    {name} said \"hi\"\n  \"\"\"") == ["  {name} said \"hi\""])
    }

    @Test func aBlockStringEscapesTheThirdQuoteOfARunAndASpaceThatEndsALine() {
        #expect(blockLines(#""""\#n  \"\"\"\"\#n  """"#) == [#"""\"""#])
        #expect(blockLines(#""""\#n  a\u{20}\u{20}\#n  """"#) == [#"a \u{20}"#])
        #expect(blockLines("\"\"\"\n  a\\tb\\u{d}\n  \"\"\"") == [#"a\tb\u{d}"#])
    }

    @Test(arguments: [
        ("300s", "5m"), ("3600s", "1h"), ("120s", "2m"), ("90s", "90s"), ("0m", "0s"), ("0h", "0s"), ("7200s", "2h"),
        ("60m", "1h"), ("9999h", "9999h"), ("10000h", "10000h"), ("35999999s", "35999999s"),
        ("36000000s", "36000000s"), ("123456789s", "123456789s")
    ])
    func aDurationIsWrittenInTheLargestUnitThatDividesIt(written: String, canonical: String) {
        #expect(duration(written) == canonical)
    }

    @Test func aCommentIsInNFCWithNoWhiteSpaceAtItsEnd() {
        #expect(LiteralSpelling.comment("// cafe\u{301} \t ") == "// caf\u{E9}")
        #expect(LiteralSpelling.comment("/// a\tb") == "/// a\tb")
    }

    @Test func importPathsSortByTheirValue() {
        let (token, bytes) = token(#""acme/\u{73}hop""#)
        #expect(LiteralSpelling.value(token, in: bytes) == "acme/shop")
    }

    /// Text made of the characters 6.9 treats apart, each written raw when it may stand raw, or as an escape.
    private static let alphabet: [(raw: String?, escape: String)] = [
        ("a", "\\u{61}"), ("\u{E9}", "\\u{e9}"), ("e", "\\u{65}"), (nil, "\\u{301}"), (nil, "\\\""), (nil, "\\\\"),
        (nil, "\\{"), (nil, "\\n"), (nil, "\\t"), (nil, "\\u{d}"), ("\u{200D}", "\\u{200D}"), ("\u{FE0F}", "\\u{fe0f}"),
        (nil, "\\u{AD}"), (nil, "\\u{200f}"), (" ", "\\u{20}"), ("\u{915}", "\\u{915}"), (nil, "\\u{94d}")
    ]

    @Test func writingAStringKeepsItsNFCValueAndIsStable() {
        checkProperty(cases: 400, seed: 69, generate: { random in
            (0..<Int.random(in: 0...12, using: &random)).map { _ in
                let choice = Self.alphabet[Int.random(in: 0..<Self.alphabet.count, using: &random)]
                return Bool.random(using: &random) ? (choice.raw ?? choice.escape) : choice.escape
            }
        }, holds: { pieces in
            let literal = "\"" + pieces.joined() + "\""
            guard let once = string(literal), let twice = string(once),
                  let value = readValue(literal), let onceValue = readValue(once) else { return false }
            return twice == once && onceValue == Normalization.nfc(value)
        })
    }
}
