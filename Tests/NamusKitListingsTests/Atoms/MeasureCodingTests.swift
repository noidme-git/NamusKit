import Foundation
import NamusKitListings
import Testing

/// What an attribute's numbers measure is kept by kind and by its unit's symbol, and a unit Foundation doesn't name
/// comes back as the marketplace's own.
struct MeasureCodingTests {
    typealias Measure = ListingAttribute.Measure

    /// The lengths Foundation names that a measure keeps as their unit.
    static let lengths: [UnitLength] = [
        .millimeters, .centimeters, .meters, .kilometers, .inches, .feet, .yards, .miles
    ]

    /// The areas Foundation names that a measure keeps as their unit.
    static let areas: [UnitArea] = [
        .squareMeters, .squareKilometers, .squareFeet, .squareYards, .squareMiles, .acres, .hectares
    ]

    /// `measure`, encoded and decoded.
    static func roundTrip(_ measure: Measure) throws -> Measure {
        try JSONDecoder().decode(Measure.self, from: JSONEncoder().encode(measure))
    }

    /// `json`, decoded as a measure.
    static func decode(_ json: String) throws -> Measure {
        try JSONDecoder().decode(Measure.self, from: Data(json.utf8))
    }

    @Test("Every length Foundation names comes back as its unit", arguments: lengths)
    func lengthRoundTrips(unit: UnitLength) throws {
        #expect(try Self.roundTrip(.length(unit)) == .length(unit))
    }

    @Test("Every area Foundation names comes back as its unit", arguments: areas)
    func areaRoundTrips(unit: UnitArea) throws {
        #expect(try Self.roundTrip(.area(unit)) == .area(unit))
    }

    @Test("Plain numbers, years, percentages and the marketplace's own unit come back as they were")
    func otherMeasuresRoundTrip() throws {
        for measure in [Measure.plain, .year, .percent, .custom(symbol: "MP"), .custom(symbol: "")] {
            #expect(try Self.roundTrip(measure) == measure)
        }
    }

    @Test("A unit is kept by its kind and its symbol")
    func keptBySymbol() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        func json(_ measure: Measure) throws -> String? {
            String(bytes: try encoder.encode(measure), encoding: .utf8)
        }
        #expect(try json(.length(.centimeters)) == #"{"kind":"length","symbol":"cm"}"#)
        #expect(try json(.area(.squareFeet)) == #"{"kind":"area","symbol":"ft²"}"#)
        #expect(try json(.year) == #"{"kind":"year"}"#)
    }

    @Test("A length or area symbol Foundation doesn't name comes back as the marketplace's own unit")
    func unknownSymbolIsCustom() throws {
        #expect(try Self.decode(#"{"kind":"length","symbol":"furlong"}"#) == .custom(symbol: "furlong"))
        #expect(try Self.decode(#"{"kind":"area","symbol":"bigha"}"#) == .custom(symbol: "bigha"))
    }

    @Test("A length the app made itself comes back as the marketplace's own unit, with its symbol")
    func madeUnitIsCustom() throws {
        let league = UnitLength(symbol: "lea", converter: UnitConverterLinear(coefficient: 4_828))
        #expect(try Self.roundTrip(.length(league)) == .custom(symbol: "lea"))
    }

    @Test("An unknown kind, or a unit without its symbol, doesn't decode")
    func malformedDoesNotDecode() {
        #expect(throws: DecodingError.self) { try Self.decode(#"{"kind":"temperature","symbol":"K"}"#) }
        #expect(throws: DecodingError.self) { try Self.decode(#"{"kind":"length"}"#) }
    }
}
