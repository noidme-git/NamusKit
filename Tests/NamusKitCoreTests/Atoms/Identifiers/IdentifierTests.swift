import Foundation
import Testing
@testable import NamusKitCore

/// An identifier made on the device and sent on a wire, in the one shape, as a kit declares one.
struct SentID: TextIdentifier, Sendable, Hashable, Codable, CodingKeyRepresentable, CustomStringConvertible {
    let rawValue: String

    init() {
        self = .random()
    }

    init?(rawValue: String) {
        guard IdentifierLimits.wire.admits(rawValue) else { return nil }
        self.rawValue = rawValue
    }
}

/// An identifier kept on the device, in the one shape.
struct KeptID: TextIdentifier, Sendable, Hashable, Codable, CodingKeyRepresentable, CustomStringConvertible {
    let rawValue: String

    init?(rawValue: String) {
        guard IdentifierLimits.device.admits(rawValue) else { return nil }
        self.rawValue = rawValue
    }
}

/// The one check every kit's identifiers pass, by where they go, and the one shape they take.
struct IdentifierTests {
    /// Text of `byteCount` bytes of UTF-8, one byte to a character.
    static func text(byteCount: Int) -> String {
        String(repeating: "a", count: byteCount)
    }

    /// `text` as a JSON string.
    static func json(_ text: String) -> Data {
        Data("\"\(text)\"".utf8)
    }

    /// Whether `error` says the data held a value of the right type that isn't valid.
    static func isDataCorrupted(_ error: DecodingError?) -> Bool {
        if case .dataCorrupted? = error { true } else { false }
    }

    // MARK: The check

    @Test("An identifier sent on a wire holds 1 to 128 bytes of UTF-8", arguments: [1, 64, 128])
    func wireAdmits(byteCount: Int) {
        #expect(IdentifierLimits.wire.admits(Self.text(byteCount: byteCount)))
    }

    @Test("An identifier sent on a wire is refused when empty or longer than 128 bytes", arguments: [0, 129, 4_096])
    func wireRefuses(byteCount: Int) {
        #expect(IdentifierLimits.wire.admits(Self.text(byteCount: byteCount)) == false)
    }

    @Test("The wire's limit counts bytes of UTF-8, not characters")
    func wireCountsBytes() {
        // "é" is two bytes of UTF-8, and "👋" four: 64 and 32 of them fill the 128 bytes.
        #expect(IdentifierLimits.wire.admits(String(repeating: "\u{E9}", count: 64)))
        #expect(IdentifierLimits.wire.admits(String(repeating: "\u{E9}", count: 64) + "a") == false)
        #expect(IdentifierLimits.wire.admits(String(repeating: "\u{1F44B}", count: 32)))
        #expect(IdentifierLimits.wire.admits(String(repeating: "\u{1F44B}", count: 33)) == false)
    }

    @Test("An identifier kept on the device holds any text but the empty one", arguments: [1, 128, 199, 4_096])
    func deviceAdmits(byteCount: Int) {
        // 199 bytes: "about:", a key's 64 hex digits, ":" and a subject of 128 bytes.
        #expect(IdentifierLimits.device.admits(Self.text(byteCount: byteCount)))
    }

    @Test("An identifier kept on the device is refused when empty")
    func deviceRefusesEmptyText() {
        #expect(IdentifierLimits.device.admits("") == false)
    }

    // MARK: The shape

    @Test("An identifier encodes as its bare text")
    func encodesAsBareText() throws {
        let identifier = try #require(SentID(rawValue: "order-17"))
        #expect(try JSONEncoder().encode(identifier) == Self.json("order-17"))
    }

    @Test("An identifier decodes from its bare text")
    func decodesFromBareText() throws {
        #expect(try JSONDecoder().decode(SentID.self, from: Self.json("order-17")) == SentID(rawValue: "order-17"))
    }

    @Test("Text the identifier's type refuses doesn't decode", arguments: [0, 129])
    func refusedTextDoesNotDecode(byteCount: Int) {
        let error = #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(SentID.self, from: Self.json(Self.text(byteCount: byteCount)))
        }
        #expect(Self.isDataCorrupted(error))
    }

    @Test("Decoding checks the text with the identifier's own limits")
    func decodingUsesTheTypesLimits() throws {
        let long = Self.json(Self.text(byteCount: 199))
        #expect(try JSONDecoder().decode(KeptID.self, from: long) == KeptID(rawValue: Self.text(byteCount: 199)))
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(SentID.self, from: long) }
    }

    @Test("A value that isn't text doesn't decode as an identifier")
    func numberDoesNotDecode() {
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(SentID.self, from: Data("17".utf8)) }
    }

    @Test("A dictionary keyed by identifiers is coded as an object keyed by their text")
    func dictionaryIsAnObject() throws {
        let counts = try [#require(SentID(rawValue: "b")): 2, #require(SentID(rawValue: "a")): 1]
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(counts)
        #expect(String(bytes: data, encoding: .utf8) == #"{"a":1,"b":2}"#)
        #expect(try JSONDecoder().decode([SentID: Int].self, from: data) == counts)
    }

    @Test("A dictionary key the identifier's type refuses doesn't decode")
    func refusedKeyDoesNotDecode() {
        let error = #expect(throws: DecodingError.self) {
            try JSONDecoder().decode([SentID: Int].self, from: Data(#"{"a":1,"":2}"#.utf8))
        }
        #expect(Self.isDataCorrupted(error))
    }

    @Test("An identifier describes itself as its text")
    func descriptionIsTheText() throws {
        let identifier = try #require(KeptID(rawValue: "about:order-17"))
        #expect(identifier.description == "about:order-17")
        #expect("\(identifier)" == "about:order-17")
    }

    // MARK: Made on the device

    /// A random identifier is made through its type's check, so text the wire's limit refused would stop the process.
    @Test("Identifiers made on the device are random, so no two are alike")
    func madeOnTheDeviceAreUnique() {
        let identifiers = (0..<1_000).map { _ in SentID() }
        #expect(Set(identifiers).count == 1_000)
    }

    @Test("An identifier made on the device has no capitals, so an app that lowercases identifiers still matches it")
    func madeOnTheDeviceAreLowercase() {
        let identifier = SentID()
        #expect(identifier.rawValue == identifier.rawValue.lowercased())
    }
}
