import Foundation
import NamusKitListings
import Testing

/// One of the kit's identifier types, so each check below runs over every one of them.
struct IdentifierType: Sendable, CustomTestStringConvertible {
    /// The type's name.
    let name: String
    /// The text an identifier made from the text keeps; nil when the type refuses the text.
    let made: @Sendable (String) -> String?
    /// Decodes an identifier from JSON and gives its text.
    let decoded: @Sendable (Data) throws -> String
    /// Encodes the identifier made from the text as JSON; nil when the type refuses the text.
    let encoded: @Sendable (String) throws -> Data?

    var testDescription: String {
        name
    }

    /// The checks for `type`.
    static func of<ID: RawRepresentable<String> & Codable & Sendable>(_ type: ID.Type) -> Self {
        IdentifierType(
            name: String(reflecting: type),
            made: { ID(rawValue: $0)?.rawValue },
            decoded: { try JSONDecoder().decode(ID.self, from: $0).rawValue },
            encoded: { text in try ID(rawValue: text).map { try JSONEncoder().encode($0) } }
        )
    }

    /// Every identifier type of the kit, each going to the backend or to other devices.
    static let all: [Self] = [
        .of(Listing.ID.self), .of(Listing.Photo.ID.self), .of(Listing.Placement.ID.self),
        .of(Listing.Placement.Kind.self), .of(ListingCategory.ID.self), .of(ListingAttribute.Key.self),
        .of(ListingOffer.ID.self), .of(Allowance.ID.self), .of(ListingPackage.ID.self), .of(SavedSearch.ID.self),
        .of(ListingDraft.ID.self), .of(ListingWrite.ID.self)
    ]
}

/// An identifier type whose identifiers are made on the device, with `init()`.
protocol MadeOnDevice: RawRepresentable<String>, Hashable {
    init()
}

extension Listing.Photo.ID: MadeOnDevice {}
extension ListingOffer.ID: MadeOnDevice {}
extension SavedSearch.ID: MadeOnDevice {}
extension ListingDraft.ID: MadeOnDevice {}
extension ListingWrite.ID: MadeOnDevice {}

/// The kit's identifiers take the one shape: 1 to 128 bytes of UTF-8, checked when they're made and when they're
/// decoded, and coded as their bare text.
struct IdentifierTests {
    /// Text of `byteCount` bytes of UTF-8, one byte to a character.
    static func text(byteCount: Int) -> String {
        String(repeating: "a", count: byteCount)
    }

    /// `text` as a JSON string.
    static func json(_ text: String) -> Data {
        Data("\"\(text)\"".utf8)
    }

    @Test("An identifier holds 1 to 128 bytes of UTF-8", arguments: IdentifierType.all)
    func admitsOneTo128Bytes(type: IdentifierType) {
        #expect(type.made("a") == "a")
        #expect(type.made(Self.text(byteCount: 128)) == Self.text(byteCount: 128))
    }

    @Test("An empty identifier, or one of 129 bytes, is refused", arguments: IdentifierType.all)
    func refusesEmptyAndLongText(type: IdentifierType) {
        #expect(type.made("") == nil)
        #expect(type.made(Self.text(byteCount: 129)) == nil)
        // 43 three-byte characters are 129 bytes: the limit counts bytes, not characters.
        #expect(type.made(String(repeating: "\u{20AC}", count: 43)) == nil)
    }

    @Test(
        "An identifier of 128 bytes decodes; an empty one, or one of 129 bytes, doesn't",
        arguments: IdentifierType.all
    )
    func decodingChecksTheText(type: IdentifierType) throws {
        #expect(try type.decoded(Self.json(Self.text(byteCount: 128))) == Self.text(byteCount: 128))
        #expect(throws: DecodingError.self) { try type.decoded(Self.json("")) }
        #expect(throws: DecodingError.self) { try type.decoded(Self.json(Self.text(byteCount: 129))) }
    }

    @Test("An identifier encodes as its bare text", arguments: IdentifierType.all)
    func encodesAsBareText(type: IdentifierType) throws {
        #expect(try type.encoded("bike-1") == Self.json("bike-1"))
    }

    @Test("A dictionary keyed by an identifier encodes as a JSON object keyed by its text")
    func dictionaryIsAnObject() throws {
        let values: [ListingAttribute.Key: AttributeValue] = [.sample("frame-size"): .number(56)]
        let data = try JSONEncoder().encode(values)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Array(object.keys) == ["frame-size"])
        #expect(try JSONDecoder().decode([ListingAttribute.Key: AttributeValue].self, from: data) == values)
    }

    @Test(
        "Identifiers made on the device are new each time, and pass the check",
        arguments: [
            { Self.madeTwice(Listing.Photo.ID.self) }, { Self.madeTwice(ListingOffer.ID.self) },
            { Self.madeTwice(SavedSearch.ID.self) }, { Self.madeTwice(ListingDraft.ID.self) },
            { Self.madeTwice(ListingWrite.ID.self) }
        ] as [@Sendable () -> [String?]]
    )
    func madeOnTheDevice(make: @Sendable () -> [String?]) {
        let texts = make()
        #expect(texts.count == 2)
        #expect(texts.allSatisfy { $0 != nil })
        #expect(texts.first != texts.last)
    }

    /// The text of two identifiers of `type` made on the device, each made again from its text through the check:
    /// nil for one the check refuses.
    static func madeTwice<ID: MadeOnDevice>(_ type: ID.Type) -> [String?] {
        [ID(), ID()].map { ID(rawValue: $0.rawValue)?.rawValue }
    }
}
