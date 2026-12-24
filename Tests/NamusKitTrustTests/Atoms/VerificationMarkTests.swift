import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitTrust
import Testing

/// A mark holds until its expiration date, and is coded in a fixed shape whose every part comes back as it was.
struct VerificationMarkTests {
    // MARK: Validity

    @Test("A mark holds up to its expiration date, and not at that moment or after it")
    func validUntilItsExpirationDate() {
        let mark = Samples.phoneMark(expirationDate: Samples.day(10))
        #expect(mark.isValid(at: Samples.day(10).addingTimeInterval(-1)))
        #expect(mark.isValid(at: Samples.day(10)) == false)
        #expect(mark.isValid(at: Samples.day(11)) == false)
    }

    @Test("A mark with no expiration date holds at any date")
    func validWithNoExpirationDate() {
        let mark = Samples.phoneMark()
        #expect(mark.isValid(at: Samples.day(-365)))
        #expect(mark.isValid(at: Samples.day(3_650)))
    }

    @Test("A mark holds before its issued date, as on a device whose clock is behind the issuer's")
    func validBeforeItsIssuedDate() {
        let mark = Samples.phoneMark(expirationDate: Samples.day(10))
        #expect(mark.isValid(at: mark.issuedDate.addingTimeInterval(-60)))
    }

    // MARK: The coded shape

    /// An encoder whose output is the same on every run: keys sorted, and dates as seconds since 1970.
    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .secondsSince1970
        return encoder
    }

    /// The decoder that reads ``encoder()``'s output.
    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }

    /// `value`'s coded form, as text.
    static func coded<Value: Encodable>(_ value: Value) throws -> String {
        try #require(String(bytes: try encoder().encode(value), encoding: .utf8))
    }

    /// `value`, encoded and decoded.
    static func roundTrip<Value: Codable>(_ value: Value) throws -> Value {
        try decoder().decode(Value.self, from: encoder().encode(value))
    }

    @Test("A mark is coded as an object of its parts, its people and its identifier as their bare text")
    func markShape() throws {
        let mark = Samples.phoneMark(expirationDate: Samples.day(10))
        let text = try Self.coded(mark)
        #expect(text == """
            {"checked":"Phone number checked","expirationDate":1800864000,"id":"mark-1","issuedDate":1797408000,\
            "issuer":"issuer-1","kind":{"kind":"phone"},"subject":"stranger-1"}
            """)
    }

    @Test("A mark with no expiration date is coded without one")
    func markShapeWithoutExpirationDate() throws {
        let text = try Self.coded(Samples.phoneMark())
        #expect(text.contains("expirationDate") == false)
        #expect(try Self.roundTrip(Samples.phoneMark()) == Samples.phoneMark())
    }

    @Test(
        "Each kind is coded by its name, and a custom kind with its own name beside it",
        arguments: [
            (VerificationMark.Kind.phone, #"{"kind":"phone"}"#),
            (.email, #"{"kind":"email"}"#),
            (.identity, #"{"kind":"identity"}"#),
            (.business, #"{"kind":"business"}"#),
            (.photo, #"{"kind":"photo"}"#),
            (.purchase, #"{"kind":"purchase"}"#),
            (.custom("trade-licence"), #"{"kind":"custom","name":"trade-licence"}"#),
            (.custom("phone"), #"{"kind":"custom","name":"phone"}"#)
        ]
    )
    func kindShape(kind: VerificationMark.Kind, coded: String) throws {
        #expect(try Self.coded(kind) == coded)
        #expect(try Self.decoder().decode(VerificationMark.Kind.self, from: Data(coded.utf8)) == kind)
    }

    @Test(
        "A kind with an unknown name, or a custom kind with no name of its own, doesn't decode",
        arguments: [#"{"kind":"address"}"#, #"{"kind":"custom"}"#, #"{}"#, #""phone""#]
    )
    func unknownKindRefused(coded: String) {
        #expect(throws: DecodingError.self) {
            try Self.decoder().decode(VerificationMark.Kind.self, from: Data(coded.utf8))
        }
    }

    @Test("An issuer's words come back as they were, whatever they hold", arguments: SampleText.edgeCases)
    func wordsRoundTrip(words: String) throws {
        var mark = Samples.phoneMark(expirationDate: Samples.day(1))
        mark.checked = words
        mark.kind = .custom(words)
        #expect(try Self.roundTrip(mark) == mark)
    }

    // MARK: The identifier

    @Test("A mark's identifier holds 1 to 128 bytes of UTF-8")
    func identifierLimits() {
        #expect(VerificationMark.ID(rawValue: "") == nil)
        #expect(VerificationMark.ID(rawValue: String(repeating: "a", count: 128))?.rawValue.utf8.count == 128)
        #expect(VerificationMark.ID(rawValue: String(repeating: "a", count: 129)) == nil)
        // Three bytes a character: 43 of them are 129 bytes.
        #expect(VerificationMark.ID(rawValue: String(repeating: "ह", count: 43)) == nil)
    }

    @Test("A mark whose identifier is empty doesn't decode")
    func emptyIdentifierRefused() throws {
        let coded = """
            {"checked":"Phone number checked","id":"","issuedDate":1797408000,\
            "issuer":"issuer-1","kind":{"kind":"phone"},"subject":"stranger-1"}
            """
        #expect(throws: DecodingError.self) {
            try Self.decoder().decode(VerificationMark.self, from: Data(coded.utf8))
        }
    }
}
