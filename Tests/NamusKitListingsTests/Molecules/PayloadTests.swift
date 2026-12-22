import Foundation
import NamusKitListings
import Testing

/// A reference to a listing as bytes, for a typed part of a message: what it carries, the limits it keeps, and what a
/// reader refuses.
struct PayloadTests {
    /// One record: its tag, its length as an unsigned LEB128 varint, then its value; tags here are under 128.
    static func record(_ tag: UInt8, _ value: some Sequence<UInt8>) -> [UInt8] {
        let bytes = Array(value)
        var length: [UInt8] = []
        var rest = bytes.count
        repeat {
            let low = UInt8(rest & 0x7F)
            rest >>= 7
            length.append(rest > 0 ? low | 0x80 : low)
        } while rest > 0
        return [tag] + length + bytes
    }

    /// A record of `text`'s UTF-8.
    static func record(_ tag: UInt8, _ text: String) -> [UInt8] {
        record(tag, Array(text.utf8))
    }

    /// The reference a payload of `bytes` reads as, in the version the kit writes.
    static func read(_ bytes: [UInt8]) throws(ListingsError) -> Listing.Reference {
        try Listing.Reference(payload: bytes, version: Listing.Reference.payloadVersion)
    }

    static let bikeID = record(1, "bike-1")

    @Test("A reference comes back from its payload as it was, with or without a price and a cover")
    func roundTrip() throws {
        let amount = try #require(Decimal(string: "450.5"))
        let full = Listing.Reference(
            id: .sample("bike-1"),
            title: "Road bicycle, 56 cm frame",
            pricing: Listing.Pricing(
                amount: amount, upperAmount: 500, currencyCode: "EUR", period: .month, isNegotiable: true
            ),
            coverURL: URL(string: "https://photos.example/1.jpg")
        )
        #expect(try Listing.Reference(payload: full.payload(), version: 1) == full)
        let bare = Listing.Reference(id: .sample("flat-1"), title: "Flat")
        #expect(try Listing.Reference(payload: bare.payload(), version: 1) == bare)
    }

    @Test("The payload is the reference's records, in the order of their tags, with no version of its own")
    func layout() throws {
        let reference = Listing.Reference(
            id: .sample("bike-1"), title: "Bike", pricing: Listing.Pricing(amount: 450, currencyCode: "EUR")
        )
        let expected = Self.bikeID + Self.record(2, "Bike") + Self.record(3, "450") + Self.record(5, "EUR")
        #expect(try reference.payload() == Data(expected))
        #expect(Listing.Reference.payloadVersion == 1)
    }

    @Test("A payload of a version the kit doesn't know is unsupported", arguments: [0, 2, -1])
    func unknownVersion(version: Int) {
        #expect(throws: ListingsError.unsupported) {
            try Listing.Reference(payload: Self.bikeID, version: version)
        }
    }

    @Test("A payload holds at most 1 KiB")
    func sizeLimit() throws {
        let header = Self.bikeID + [99, 0xF5, 0x07]
        let filling = [UInt8](repeating: 0x2E, count: 1_024 - header.count)
        #expect(try Self.read(header + filling).id == .sample("bike-1"))
        let over = Self.bikeID + Self.record(99, [UInt8](repeating: 0x2E, count: filling.count + 1))
        #expect(over.count == 1_025)
        #expect(throws: ListingsError.malformed) { try Self.read(over) }
    }

    @Test("A tag the kit doesn't know is skipped")
    func unknownTagSkipped() throws {
        let reference = try Self.read(Self.bikeID + Self.record(50, "a later field") + Self.record(2, "Bike"))
        #expect(reference == Listing.Reference(id: .sample("bike-1"), title: "Bike"))
    }

    @Test(
        "An amount that isn't plain digits, with at most one point between them, is refused",
        arguments: ["4.5.0", "-3", "NaN", "1e5", "", " 12", "12.", ".5", "1,5", "١٢"]
    )
    func malformedAmount(text: String) {
        let payload = Self.bikeID + Self.record(3, text) + Self.record(5, "EUR")
        #expect(throws: ListingsError.malformed) { try Self.read(payload) }
    }

    @Test("A payload without an identifier, or with one over 128 bytes, is refused")
    func identifier() {
        #expect(throws: ListingsError.malformed) { try Self.read(Self.record(2, "Bike")) }
        let long = String(repeating: "b", count: 129)
        #expect(throws: ListingsError.malformed) { try Self.read(Self.record(1, long)) }
        #expect((try? Self.read(Self.record(1, String(long.dropFirst())))) != nil)
    }

    @Test("A price needs an amount and a three-letter currency, and its period is one the kit knows")
    func priceFields() {
        let refused: [[UInt8]] = [
            Self.record(5, "EUR"),
            Self.record(3, "450"),
            Self.record(3, "450") + Self.record(5, "euro"),
            Self.record(3, "450") + Self.record(5, "eur"),
            Self.record(3, "450") + Self.record(5, "EUR") + Self.record(6, "fortnight"),
            Self.record(3, "450") + Self.record(5, "EUR") + Self.record(8, [2])
        ]
        for fields in refused {
            #expect(throws: ListingsError.malformed) { try Self.read(Self.bikeID + fields) }
        }
    }

    @Test("A title is cut to 256 bytes on a character's edge, and a longer one is refused")
    func titleLimit() throws {
        let title = String(repeating: "a", count: 255) + "👍🏽"
        let reference = Listing.Reference(id: .sample("bike-1"), title: title)
        #expect(try Self.read(Array(reference.payload())).title == String(repeating: "a", count: 255))
        let long = Self.bikeID + Self.record(2, String(repeating: "a", count: 257))
        #expect(throws: ListingsError.malformed) { try Self.read(long) }
    }

    @Test("A cover that isn't an https address with a host, of at most 512 bytes, is left out, and refused when read")
    func coverLimit() throws {
        let long = "https://photos.example/" + String(repeating: "p", count: 490)
        let unwritten = [long, "http://photos.example/1.jpg", "https:photo.jpg", "https:///p.jpg"]
        for text in unwritten {
            let reference = Listing.Reference(
                id: .sample("bike-1"), title: "Bike", coverURL: try #require(URL(string: text))
            )
            #expect(try Self.read(Array(reference.payload())).coverURL == nil, "\(text)")
        }
        for text in unwritten + ["file:///private/1.jpg", "https://"] {
            #expect(throws: ListingsError.malformed) { try Self.read(Self.bikeID + Self.record(7, text)) }
        }
    }

    @Test("A price the kit can't write plainly makes no payload")
    func unwritablePrice() {
        for pricing in [
            Listing.Pricing(amount: -1, currencyCode: "EUR"),
            Listing.Pricing(amount: .nan, currencyCode: "EUR"),
            Listing.Pricing(amount: 450, currencyCode: "EURO")
        ] {
            let reference = Listing.Reference(id: .sample("bike-1"), title: "Bike", pricing: pricing)
            #expect(throws: ListingsError.malformed) { try reference.payload() }
        }
    }
}
