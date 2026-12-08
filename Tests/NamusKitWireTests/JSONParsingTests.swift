import Foundation
import Testing
@testable import NamusKitWire

struct JSONParsingTests {
    @Test func parsesEveryKindOfValue() throws {
        let text = " \t\r\n" + #"{ "n" : null , "t":true,"f":false,"x":-2.5E0,"s":"s","a":[1,[]],"o":{"k":{}} }"# + "\n"
        let expected: JSONValue = [
            "n": nil, "t": true, "f": false, "x": -2.5, "s": "s", "a": [1, []], "o": ["k": [:]]
        ]
        #expect(try parse(text) == expected)
    }

    @Test(arguments: [
        ("null", nil), ("true", true), ("false", false), ("-0", 0), ("1.5e2", 150), (#""""#, ""), ("[]", []),
        ("{}", [:])
    ] as [(String, JSONValue)])
    func parsesAnyValueAtTheTop(text: String, value: JSONValue) throws {
        #expect(try parse(text) == value)
    }

    @Test func decodesEscapesAndSurrogatePairs() throws {
        let text = #"["\ud83d\ude00\uD83D\uDE00\u00e9\u0000\n\"\\\/\b\f\r\t", "A€😀\u007F"]"#
        #expect(try parse(text) == ["😀😀é\u{0}\n\"\\/\u{8}\u{C}\r\t", "A€😀\u{7F}"])
    }

    /// RFC 8785 §3.1: parsers disagree on a repeated key (most keep the last, `JSONDecoder` the first), so a
    /// document with one is refused, at the repeat's offset.
    @Test(arguments: [
        (#"{"a":1,"a":2}"#, 7), (#"{"a":1,"b":{"c":true,"c":true}}"#, 21), (#"{"a":1,"\u0061":2}"#, 7),
        ("{\"\u{E9}\":1,\"e\u{301}\":2}", 8)
    ])
    func refusesARepeatedKey(text: String, offset: Int) {
        #expect(throws: WireError.duplicateKey(offset: offset)) { try parse(text) }
    }

    /// A surrogate on its own names no character, so the string isn't Unicode and can't be signed.
    @Test(arguments: [
        #"["\ud800"]"#, #"["\udc00"]"#, #"["\ud800A"]"#, #"["\ud800\n"]"#, #"["\ude00\ud83d"]"#,
        #"["\ud800\ud800"]"#
    ])
    func refusesALoneSurrogate(text: String) {
        #expect(throws: WireError.invalidCharacter(offset: 2)) { try parse(text) }
    }

    @Test(arguments: [
        ("", WireError.truncated), (" \n", .truncated), ("[1", .truncated), (#"["abc"#, .truncated),
        (#"{"a":"#, .truncated), ("[tru", .truncated), ("-", .truncated), (#"["\"#, .truncated),
        (#"["\ud800"#, .truncated), (#"["\ud800\"#, .truncated), (#"["\u12"#, .truncated),
        ("[1,]", .invalidCharacter(offset: 3)), (#"{"a":1,}"#, .invalidCharacter(offset: 7)),
        ("[01]", .invalidCharacter(offset: 2)), ("[1.]", .invalidCharacter(offset: 3)),
        ("[.5]", .invalidCharacter(offset: 1)), ("[+1]", .invalidCharacter(offset: 1)),
        ("[-]", .invalidCharacter(offset: 2)), ("[1e]", .invalidCharacter(offset: 3)),
        ("[1e+]", .invalidCharacter(offset: 4)), ("[NaN]", .invalidCharacter(offset: 1)),
        ("[-Infinity]", .invalidCharacter(offset: 2)), ("[tru]", .invalidCharacter(offset: 4)),
        (#"{"a" 1}"#, .invalidCharacter(offset: 5)), ("{a:1}", .invalidCharacter(offset: 1)),
        ("[1 2]", .invalidCharacter(offset: 3)), ("'a'", .invalidCharacter(offset: 0)),
        ("/* note */ 1", .invalidCharacter(offset: 0)), ("[\"a\u{1}\"]", .invalidCharacter(offset: 3)),
        (#"["\x"]"#, .invalidCharacter(offset: 3)), (#"["\u12G4"]"#, .invalidCharacter(offset: 6)),
        ("\u{FEFF}[1]", .invalidCharacter(offset: 0)),
        ("[1] x", .trailingBytes(count: 1)), ("{}{}", .trailingBytes(count: 2)), ("1 2", .trailingBytes(count: 1))
    ] as [(String, WireError)])
    func refusesWhatJSONDoesntAllow(text: String, error: WireError) {
        #expect(throws: error) { try parse(text) }
    }

    @Test(arguments: [
        [0x5B, 0x22, 0xC3, 0x28, 0x22, 0x5D],
        [0x5B, 0x22, 0xED, 0xA0, 0x80, 0x22, 0x5D],
        [0x5B, 0x22, 0xC0, 0xAF, 0x22, 0x5D]
    ] as [[UInt8]])
    func refusesStringsThatArentUTF8(bytes: [UInt8]) {
        #expect(throws: WireError.invalidUTF8) { try JSONValue(parsing: bytes) }
    }

    @Test func refusesTextOutsideStringsThatIsntASCII() {
        let bytes = Data([0x5B, 0xC3, 0xA9, 0x5D])
        #expect(throws: WireError.invalidCharacter(offset: 1)) { try JSONValue(parsing: bytes) }
    }

    /// Numbers a double can't carry, or that a double would turn into a different 64-bit integer.
    @Test(arguments: [
        "1e400", "-1e400", "1e-400", "-1e-400", "9007199254740993", "-9007199254740993", "18446744073709551615",
        "12345678901234567890", "9.007199254740993e15", "9007199254740993.0", "90071992547409930e-1"
    ])
    func refusesNumbersADoubleCantCarry(text: String) {
        #expect(throws: WireError.unrepresentableNumber) { try parse(text) }
    }

    /// A large double reads back whether its text is how JavaScript writes it or its exact value; past 64 bits an
    /// integer rounds, as in any JSON parser.
    @Test(arguments: [
        ("9007199254740992", 0x1p53), ("1152921504606847000", 0x1p60), ("1.152921504606847e+18", 0x1p60),
        ("-1152921504606847000", -0x1p60), ("1152921504606846976", 0x1p60), ("9223372036854775808", 0x1p63),
        ("18446744073709552000", 0x1p64), ("1180591620717411303425", 0x1p70), ("-9223372036854775809", -0x1p63),
        ("1e23", 1e23), ("5e-324", 5e-324), ("-0", 0), ("0e400", 0), ("0.000e-999999999999999999999", 0)
    ] as [(String, Double)])
    func readsNumbersADoubleCarries(text: String, number: Double) throws {
        #expect(try parse(text) == .number(number))
    }

    @Test func readsBackGeneratedLargeDoublesFromTheirCanonicalText() throws {
        var generator = SeededGenerator(seed: 0x2054)
        for index in 0..<400 {
            let number = generator.largeWholeDouble()
            let text = try CanonicalJSONEncoder.canonicalNumber(number)
            #expect(try parse(text) == .number(number), "case \(index): \(text)")
        }
    }

    @Test func parsesNestingUpToTheMaximum() throws {
        let depth = JSONParser.maximumDepth
        var expected: JSONValue = []
        for _ in 1..<depth { expected = [expected] }
        #expect(try parse(String(repeating: "[", count: depth) + String(repeating: "]", count: depth)) == expected)
    }

    /// Deeper nesting is refused rather than parsed, so hostile input can't exhaust the stack.
    @Test func refusesNestingDeeperThanTheMaximum() {
        let depth = JSONParser.maximumDepth + 1
        let refusal = WireError.depthExceedsMaximum(maximum: JSONParser.maximumDepth)
        #expect(throws: refusal) {
            try parse(String(repeating: "[", count: depth) + String(repeating: "]", count: depth))
        }
        #expect(throws: refusal) {
            try parse(String(repeating: #"{"a":"#, count: depth) + "1" + String(repeating: "}", count: depth))
        }
        #expect(throws: refusal) { try parse(String(repeating: "[", count: 100_000)) }
    }

    /// Offsets count from the first of the bytes given, even in a slice of larger data.
    @Test func countsOffsetsFromTheStartOfTheGivenBytes() {
        let bytes = Data("xx[1,]".utf8)[2...]
        #expect(throws: WireError.invalidCharacter(offset: 3)) { try JSONValue(parsing: bytes) }
    }

    /// Whatever `JSONEncoder` writes, however it's formatted, parses back to the value it wrote.
    @Test func parsesWhatJSONEncoderWrites() throws {
        let formattings: [JSONEncoder.OutputFormatting] = [[], .prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        var generator = SeededGenerator(seed: 0x75E)
        for index in 0..<300 {
            let value = generator.jsonValue(depth: 3)
            let encoder = JSONEncoder()
            encoder.outputFormatting = formattings[index % formattings.count]
            #expect(try JSONValue(parsing: encoder.encode(value)) == value, "case \(index)")
        }
    }

    /// On a document without repeated keys, the strict and the lenient path read the same value.
    @Test func readsWhatJSONDecoderReads() throws {
        var generator = SeededGenerator(seed: 0xDEC0)
        for index in 0..<300 {
            let bytes = try JSONEncoder().encode(generator.jsonValue(depth: 3))
            #expect(try JSONValue(parsing: bytes) == JSONDecoder().decode(JSONValue.self, from: bytes), "case \(index)")
        }
    }

    private func parse(_ text: String) throws(WireError) -> JSONValue {
        try JSONValue(parsing: Data(text.utf8))
    }
}
