import Foundation

extension ListingAttribute {
    /// What an attribute's numbers measure, so they're written in the right units: plain numbers, years,
    /// percentages, lengths, areas, or the marketplace's own unit.
    ///
    /// It's coded by kind, with a unit by its symbol: the lengths and areas Foundation names decode to their unit,
    /// and any other symbol decodes as the marketplace's own unit, ``custom(symbol:)``, which is written after the
    /// number as it is.
    public enum Measure: Sendable, Hashable, Codable {
        /// Plain numbers, such as a count of rooms.
        case plain
        /// Years, such as when something was made.
        case year
        /// Fractions shown as percentages: 0.1 is 10%.
        case percent
        /// Lengths in a unit, such as a frame size in centimetres.
        case length(UnitLength)
        /// Areas in a unit, such as a flat's floor in square metres.
        case area(UnitArea)
        /// Numbers in the marketplace's own unit, written after the number as it is, such as "MP".
        case custom(symbol: String)
    }
}

extension ListingAttribute.Measure {
    /// The lengths decoded by their symbols: millimetres, centimetres, metres, kilometres, inches, feet, yards and
    /// miles.
    static let lengthUnits: [UnitLength] = [
        .millimeters, .centimeters, .meters, .kilometers, .inches, .feet, .yards, .miles
    ]

    /// The areas decoded by their symbols: square metres, square kilometres, square feet, square yards, square miles,
    /// acres and hectares.
    static let areaUnits: [UnitArea] = [
        .squareMeters, .squareKilometers, .squareFeet, .squareYards, .squareMiles, .acres, .hectares
    ]

    /// The fields a measure is coded in.
    private enum CodingKeys: String, CodingKey {
        case kind
        case symbol
    }

    /// The kinds a measure is coded as.
    private enum Kind: String, Codable {
        case plain
        case year
        case percent
        case length
        case area
        case custom
    }

    /// Decodes a measure from its kind and, for a unit, its symbol: a length or area Foundation names by that symbol
    /// becomes that unit, and any other symbol the marketplace's own unit.
    ///
    /// - Throws: `DecodingError` when the kind is unknown, or a unit's symbol is missing.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .kind) {
        case .plain:
            self = .plain
        case .year:
            self = .year
        case .percent:
            self = .percent
        case .length:
            let symbol = try container.decode(String.self, forKey: .symbol)
            self = Self.lengthUnits.first { $0.symbol == symbol }.map(Self.length) ?? .custom(symbol: symbol)
        case .area:
            let symbol = try container.decode(String.self, forKey: .symbol)
            self = Self.areaUnits.first { $0.symbol == symbol }.map(Self.area) ?? .custom(symbol: symbol)
        case .custom:
            self = .custom(symbol: try container.decode(String.self, forKey: .symbol))
        }
    }

    /// Encodes the measure's kind and, for a unit, the unit's symbol.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .plain:
            try container.encode(Kind.plain, forKey: .kind)
        case .year:
            try container.encode(Kind.year, forKey: .kind)
        case .percent:
            try container.encode(Kind.percent, forKey: .kind)
        case .length(let unit):
            try container.encode(Kind.length, forKey: .kind)
            try container.encode(unit.symbol, forKey: .symbol)
        case .area(let unit):
            try container.encode(Kind.area, forKey: .kind)
            try container.encode(unit.symbol, forKey: .symbol)
        case .custom(let symbol):
            try container.encode(Kind.custom, forKey: .kind)
            try container.encode(symbol, forKey: .symbol)
        }
    }
}
