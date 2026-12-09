import Foundation
import Testing
@testable import NamusKitWire

struct CanonicalJSONTests {
    private let encoder = CanonicalJSONEncoder()

    /// RFC 8785 Appendix B: IEEE 754 doubles and their canonical text.
    @Test(arguments: [
        (0x0000_0000_0000_0000, "0"), (0x8000_0000_0000_0000, "0"), (0x0000_0000_0000_0001, "5e-324"),
        (0x8000_0000_0000_0001, "-5e-324"), (0x7FEF_FFFF_FFFF_FFFF, "1.7976931348623157e+308"),
        (0xFFEF_FFFF_FFFF_FFFF, "-1.7976931348623157e+308"), (0x4340_0000_0000_0000, "9007199254740992"),
        (0xC340_0000_0000_0000, "-9007199254740992"), (0x4430_0000_0000_0000, "295147905179352830000"),
        (0x44B5_2D02_C7E1_4AF5, "9.999999999999997e+22"), (0x44B5_2D02_C7E1_4AF6, "1e+23"),
        (0x44B5_2D02_C7E1_4AF7, "1.0000000000000001e+23"), (0x444B_1AE4_D6E2_EF4E, "999999999999999700000"),
        (0x444B_1AE4_D6E2_EF4F, "999999999999999900000"), (0x444B_1AE4_D6E2_EF50, "1e+21"),
        (0x3EB0_C6F7_A0B5_ED8C, "9.999999999999997e-7"), (0x3EB0_C6F7_A0B5_ED8D, "0.000001"),
        (0x41B3_DE43_5555_5553, "333333333.3333332"), (0x41B3_DE43_5555_5554, "333333333.33333325"),
        (0x41B3_DE43_5555_5555, "333333333.3333333"), (0x41B3_DE43_5555_5556, "333333333.3333334"),
        (0x41B3_DE43_5555_5557, "333333333.33333343"), (0xBECB_F647_612F_3696, "-0.0000033333333333333333"),
        (0x4314_3FF3_C1CB_0959, "1424953923781206.2")
    ] as [(UInt64, String)])
    func writesNumbersAsRFC8785Does(bits: UInt64, text: String) throws {
        #expect(try encoder.encode(.number(Double(bitPattern: bits))) == Data(text.utf8))
    }

    @Test(arguments: [
        (1.0, "1"), (100.0, "100"), (0.5, "0.5"), (-1.5, "-1.5"), (1e-7, "1e-7"), (123e18, "123000000000000000000")
    ])
    func writesEverydayNumbers(number: Double, text: String) throws {
        #expect(try CanonicalJSONEncoder.canonicalNumber(number) == text)
    }

    @Test(arguments: [Double.nan, .infinity, -.infinity])
    func refusesNumbersJSONCantCarry(number: Double) {
        #expect(throws: WireError.unrepresentableNumber) { try encoder.encode(.number(number)) }
    }

    /// Whatever bits a finite double has, its canonical text reads back as the same double.
    @Test func numbersRoundTripThroughTheirText() throws {
        var generator = SeededGenerator(seed: 0x8785)
        for _ in 0..<5_000 {
            let number = Double(bitPattern: generator.next())
            guard number.isFinite else { continue }
            let text = try CanonicalJSONEncoder.canonicalNumber(number)
            #expect(Double(text) == number, "\(number.bitPattern) → \(text)")
        }
    }

    @Test func escapesOnlyWhatJSONRequires() throws {
        let value: JSONValue = .string("\u{0}\u{1F}\"\\/\u{7F}é€😀\u{2028}\n\t\r\u{8}\u{C}")
        let expected = #""\u0000\u001f\"\\/"# + "\u{7F}é€😀\u{2028}" + #"\n\t\r\b\f""#
        #expect(try encoder.encode(value) == Data(expected.utf8))
    }

    /// RFC 8785 §3.2.3: keys sort by UTF-16 code units, so 😀 (D83D DE00) comes before U+FB33.
    @Test func sortsKeysByUTF16CodeUnits() throws {
        let value: JSONValue = [
            "\u{20AC}": 4, "\r": 0, "\u{FB33}": 6, "1": 1, "😀": 5, "\u{80}": 2, "\u{F6}": 3
        ]
        let expected = "{\"\\r\":0,\"1\":1,\"\u{80}\":2,\"\u{F6}\":3,\"\u{20AC}\":4,\"😀\":5,\"\u{FB33}\":6}"
        #expect(try encoder.encode(value) == Data(expected.utf8))
    }

    @Test func writesNestedValuesWithoutWhitespace() throws {
        let value: JSONValue = ["b": [1, true, nil, "x"], "a": ["y": [:], "x": []], "c": 2.5]
        #expect(try encoder.encode(value) == Data(#"{"a":{"x":[],"y":{}},"b":[1,true,null,"x"],"c":2.5}"#.utf8))
    }

    @Test func encodesEncodableValuesThroughJSONEncoder() throws {
        struct Request: Encodable {
            var name: String
            var count: Int
            var tags: [String]
            var note: String?
        }
        let bytes = try encoder.encode(Request(name: "x", count: 3, tags: ["a"], note: nil))
        #expect(bytes == Data(#"{"count":3,"name":"x","tags":["a"]}"#.utf8))
    }

    @Test func usesTheGivenEncodersStrategies() throws {
        struct Stamp: Encodable {
            var date: Date
        }
        let jsonEncoder = JSONEncoder()
        jsonEncoder.dateEncodingStrategy = .secondsSince1970
        let stamp = Stamp(date: Date(timeIntervalSince1970: 1_700_000_000))
        let bytes = try CanonicalJSONEncoder(encoder: jsonEncoder).encode(stamp)
        #expect(bytes == Data(#"{"date":1700000000}"#.utf8))
    }

    /// An integer a double can't hold is refused rather than rounded into a different number.
    @Test func refusesIntegersADoubleCantHold() {
        struct Identifier: Encodable {
            var id: Int64
        }
        #expect(throws: WireError.unrepresentableNumber) {
            try encoder.encode(Identifier(id: 9_007_199_254_740_993))
        }
        #expect(throws: WireError.unrepresentableNumber) {
            try JSONDecoder().decode(JSONValue.self, from: Data("[18446744073709551615]".utf8))
        }
    }

    @Test func acceptsTheLargestExactIntegers() throws {
        struct Identifier: Encodable {
            var id: Int64
        }
        #expect(try encoder.encode(Identifier(id: 9_007_199_254_740_992)) == Data(#"{"id":9007199254740992}"#.utf8))
    }

    /// JavaScript, RFC 8785 and this encoder write most doubles from 2⁵³ up in digits that aren't the double's exact
    /// value: 2⁶⁰ is 1152921504606846976, written 1152921504606847000. That text reads back as the double.
    @Test func readsBackALargeDoubleFromItsCanonicalText() throws {
        let text = try CanonicalJSONEncoder.canonicalNumber(0x1p60)
        #expect(text == "1152921504606847000")
        #expect(try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8)) == .number(0x1p60))
        #expect(try JSONDecoder().decode(JSONValue.self, from: Data("-\(text)".utf8)) == .number(-0x1p60))
    }

    @Test func readsBackGeneratedLargeDoublesFromTheirCanonicalText() throws {
        var generator = SeededGenerator(seed: 0x2053)
        for index in 0..<400 {
            let number = generator.largeWholeDouble()
            let bytes = try encoder.encode(.number(number))
            #expect(try JSONDecoder().decode(JSONValue.self, from: bytes) == .number(number), "case \(index)")
        }
    }

    @Test func canonicalizesAnEncodableHoldingALargeDouble() throws {
        struct Reading: Encodable {
            var value: Double
        }
        #expect(try encoder.encode(Reading(value: 0x1p60)) == Data(#"{"value":1152921504606847000}"#.utf8))
    }

    /// Past 64 bits an integer rounds to the nearest double, as in any JSON parser: 2⁷⁰ + 1 reads as 2⁷⁰.
    @Test func roundsIntegersBeyond64Bits() throws {
        let value = try JSONDecoder().decode(JSONValue.self, from: Data("[1180591620717411303425]".utf8))
        #expect(value == [.number(0x1p70)])
    }

    /// A value of the right kind that can't be read reports why, not a mismatch from the last kind tried.
    @Test func reportsTheErrorOfTheValuesOwnKind() {
        #expect(throws: WireError.unrepresentableNumber) {
            try JSONDecoder().decode(JSONValue.self, from: Data("[1e400]".utf8))
        }
        #expect(throws: WireError.unrepresentableNumber) {
            try JSONDecoder().decode(JSONValue.self, from: Data("[1e-400]".utf8))
        }
        let surrogateError = #expect(throws: (any Error).self) {
            try JSONDecoder().decode(JSONValue.self, from: Data(#"["\ud800"]"#.utf8))
        }
        #expect(isTypeMismatch(surrogateError) == false, "\(String(describing: surrogateError))")
    }

    /// The same document, however it was formatted, canonicalizes to the same bytes.
    @Test func canonicalizesReceivedJSON() throws {
        let received = Data(#"{ "b" : [ 1.0E2 , -0 ], "a" : "\u0041\/" }"#.utf8)
        #expect(try encoder.encode(JSONValue(parsing: received)) == Data(#"{"a":"A/","b":[100,0]}"#.utf8))
    }

    /// Equality follows Swift's strings, so two values can be equal while their canonical bytes differ: compare the
    /// bytes where that matters.
    @Test func equalValuesCanHaveDifferentCanonicalBytes() throws {
        let composed: JSONValue = ["\u{E9}": "\u{E9}"]
        let decomposed: JSONValue = ["e\u{301}": "e\u{301}"]
        #expect(composed == decomposed)
        #expect(try encoder.encode(composed) == Data(#"{"\#u{E9}":"\#u{E9}"}"#.utf8))
        #expect(try encoder.encode(decomposed) == Data(#"{"e\#u{301}":"e\#u{301}"}"#.utf8))
    }

    /// RFC 8785 §3.2.4's example: parsed, then canonicalized.
    @Test func canonicalizesTheRFCExample() throws {
        let received = #"""
            {
              "numbers": [333333333.33333329, 1E30, 4.50,
                          2e-3, 0.000000000000000000000000001],
              "string": "\u20ac$\u000F\u000aA'\u0042\u0022\u005c\\\"\/",
              "literals": [null, true, false]
            }
            """#
        let expected = #"{"literals":[null,true,false],"numbers":[333333333.3333333,1e+30,4.5,0.002,1e-27],"#
            + #""string":"€$\u000f\nA'B\"\\\\\"/"}"#
        #expect(try encoder.encode(JSONValue(parsing: Data(received.utf8))) == Data(expected.utf8))
    }

    /// Canonical bytes parse back to the same value, and canonicalizing them again changes nothing.
    @Test func generatedValuesRoundTripAndCanonicalizationIsIdempotent() throws {
        var generator = SeededGenerator(seed: 0x15017)
        for index in 0..<300 {
            let value = generator.jsonValue(depth: 3)
            let bytes = try encoder.encode(value)
            let parsed = try JSONValue(parsing: bytes)
            #expect(parsed == value, "case \(index)")
            #expect(try encoder.encode(parsed) == bytes, "case \(index)")
        }
    }

    @Test func decodesEveryKindOfValue() throws {
        let json = Data(#"{"n":null,"t":true,"f":false,"x":-2.5,"s":"s","a":[1,[]],"o":{"k":{}}}"#.utf8)
        let expected: JSONValue = [
            "n": nil, "t": true, "f": false, "x": -2.5, "s": "s", "a": [1, []], "o": ["k": [:]]
        ]
        #expect(try JSONDecoder().decode(JSONValue.self, from: json) == expected)
    }

    /// A decoder whose format has non-finite numbers, such as a property list's, can't put one in a JSON value.
    @Test(arguments: [Double.nan, .infinity, -.infinity])
    func refusesNonFiniteNumbersFromAnyDecoder(number: Double) throws {
        let propertyList = try PropertyListEncoder().encode([number])
        #expect(throws: WireError.unrepresentableNumber) {
            try PropertyListDecoder().decode(JSONValue.self, from: propertyList)
        }
    }

    private func isTypeMismatch(_ error: (any Error)?) -> Bool {
        guard let decodingError = error as? DecodingError, case .typeMismatch = decodingError else { return false }
        return true
    }
}
