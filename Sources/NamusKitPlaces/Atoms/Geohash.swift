import Foundation

/// A geohash: a cell of a grid over the Earth, named by a short string such as `"gcpvj"`, that's the same for everyone
/// who's in it. Apps use them as names for nearby channels, and to make a location coarse.
///
/// Each character splits its parent cell into 32, alternating between longitude and latitude, so a longer geohash is
/// a smaller cell inside every shorter one it starts with: `"gcpvj0"` is inside `"gcpvj"`. Cells of the same length
/// are about this size at the equator, and narrower towards the poles:
///
/// | Length | Width × height |
/// |---|---|
/// | 1 | 5,000 × 5,000 km |
/// | 2 | 1,250 × 625 km |
/// | 3 | 156 × 156 km |
/// | 4 | 39 × 19.5 km |
/// | 5 | 4.9 × 4.9 km |
/// | 6 | 1.2 × 0.61 km |
/// | 7 | 153 × 153 m |
/// | 8 | 38 × 19 m |
/// | 9 | 4.8 × 4.8 m |
///
/// ```swift
/// let cell = Geohash(here, length: 5)
/// let channels = Geohash.cells(covering: Region(center: here, radius: .kilometers(2)))
/// ```
///
/// A geohash is a location, as precise as its length, so it isn't `CustomStringConvertible`: read ``rawValue`` where
/// it's needed, and don't log it.
public struct Geohash: Sendable, Hashable, RawRepresentable, Codable {
    /// The longest geohash the kit makes or reads: 12 characters, a cell of a few centimetres.
    public static let maximumLength = 12

    /// The geohash in lower case, such as `"gcpvj"`.
    public let rawValue: String

    /// Reads a geohash, or gives nil when `rawValue` is empty, longer than ``maximumLength``, or has a character
    /// outside the geohash alphabet (digits and lower-case letters except a, i, l and o). Upper-case letters are read
    /// as lower-case.
    public init?(rawValue: String) {
        let lowercased = rawValue.lowercased()
        guard (1...Self.maximumLength).contains(lowercased.count),
              lowercased.allSatisfy({ Self.values[$0] != nil }) else { return nil }
        self.rawValue = lowercased
    }

    /// The geohash of the cell of `length` characters that `coordinate` is in.
    ///
    /// A coordinate on a line between two cells is in the cell to its north or east, except on the North Pole and the
    /// 180th meridian, which belong to the cells below and west of them.
    ///
    /// - Parameters:
    ///   - coordinate: A point in the cell.
    ///   - length: How many characters, from 1 to ``maximumLength``.
    /// - Precondition: `length` is from 1 to ``maximumLength``.
    public init(_ coordinate: Coordinate, length: Int) {
        precondition(
            (1...Self.maximumLength).contains(length),
            "A geohash has from 1 to \(Self.maximumLength) characters."
        )
        var latitudes = (low: -90.0, high: 90.0)
        var longitudes = (low: -180.0, high: 180.0)
        var characters: [Character] = []
        characters.reserveCapacity(length)
        var value = 0
        var bit = 0
        var isLongitude = true
        while characters.count < length {
            if isLongitude {
                let middle = (longitudes.low + longitudes.high) / 2
                if coordinate.longitude >= middle {
                    value |= 1 << (4 - bit)
                    longitudes.low = middle
                } else {
                    longitudes.high = middle
                }
            } else {
                let middle = (latitudes.low + latitudes.high) / 2
                if coordinate.latitude >= middle {
                    value |= 1 << (4 - bit)
                    latitudes.low = middle
                } else {
                    latitudes.high = middle
                }
            }
            isLongitude.toggle()
            if bit == 4 {
                characters.append(Self.alphabet[value])
                value = 0
                bit = 0
            } else {
                bit += 1
            }
        }
        rawValue = String(characters)
    }

    /// Decodes a geohash written as a string.
    ///
    /// - Throws: `DecodingError.dataCorrupted` when the string isn't a geohash.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let geohash = Geohash(rawValue: try container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "A geohash of 1 to \(Self.maximumLength) characters from its alphabet was expected."
            )
        }
        self = geohash
    }

    /// Encodes the geohash as its string.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    /// How many characters the geohash has: the longer, the smaller its cell.
    public var length: Int {
        rawValue.count
    }

    /// The cell's edges.
    public var bounds: Bounds {
        var latitudes = (low: -90.0, high: 90.0)
        var longitudes = (low: -180.0, high: 180.0)
        var isLongitude = true
        for character in rawValue {
            guard let value = Self.values[character] else { continue }
            for shift in (0..<5).reversed() {
                let isUpper = value & (1 << shift) != 0
                if isLongitude {
                    let middle = (longitudes.low + longitudes.high) / 2
                    if isUpper { longitudes.low = middle } else { longitudes.high = middle }
                } else {
                    let middle = (latitudes.low + latitudes.high) / 2
                    if isUpper { latitudes.low = middle } else { latitudes.high = middle }
                }
                isLongitude.toggle()
            }
        }
        return Bounds(south: latitudes.low, north: latitudes.high, west: longitudes.low, east: longitudes.high)
    }

    /// The middle of the cell.
    public var center: Coordinate {
        bounds.center
    }

    /// How far the cell's farthest point is from its ``center``: how far a point in the cell can be from the centre.
    ///
    /// A location snapped to the centre is this far off at most, and a circle widened by it around the centre holds
    /// every circle of the first radius around a point of the cell.
    public var halfDiagonal: Distance {
        let bounds = bounds
        let center = bounds.center
        // A cell's widest edge is the one nearer the equator, so its farthest corners are there.
        return max(
            center.distance(to: Coordinate(checkedLatitude: bounds.north, longitude: bounds.east)),
            center.distance(to: Coordinate(checkedLatitude: bounds.south, longitude: bounds.east))
        )
    }

    /// The cell one character shorter that this one is in, or nil for a geohash of one character.
    public var parent: Geohash? {
        guard length > 1 else { return nil }
        return Geohash(trusted: String(rawValue.dropLast()))
    }

    /// This cell and the cells it's in whose lengths are in `lengths`, coarsest first, each inside the one before:
    /// the cells a post is filed under, so that a reader who asks for cells of any of those lengths finds it, since
    /// relays match a cell exactly. Lengths longer than the cell's own, and below 1, are left out.
    ///
    /// ```swift
    /// Geohash(rawValue: "u4pruydqqvj")?.chain(lengths: 3...6)   // "u4p", "u4pr", "u4pru", "u4pruy"
    /// ```
    public func chain(lengths: ClosedRange<Int>) -> [Geohash] {
        let shortest = max(lengths.lowerBound, 1)
        let longest = min(lengths.upperBound, length)
        guard shortest <= longest else { return [] }
        return (shortest...longest).map { Geohash(trusted: String(rawValue.prefix($0))) }
    }

    /// Whether `coordinate` is in this cell: whether its geohash of this length is this one.
    public func contains(_ coordinate: Coordinate) -> Bool {
        Geohash(coordinate, length: length) == self
    }

    /// Whether `other` is this cell or a smaller one inside it.
    public func contains(_ other: Geohash) -> Bool {
        other.rawValue.hasPrefix(rawValue)
    }

    /// A geohash from a string already known to be one.
    init(trusted rawValue: String) {
        self.rawValue = rawValue
    }

    /// The edges of a geohash cell, in degrees. A cell holds its south and west edges, and its north and east edges
    /// only on the North Pole and the 180th meridian.
    ///
    /// Only a geohash makes its bounds, so the edges are always a cell's, and its ``center`` always a valid coordinate.
    public struct Bounds: Sendable, Hashable {
        /// The latitude of the southern edge.
        public let south: Double
        /// The latitude of the northern edge.
        public let north: Double
        /// The longitude of the western edge.
        public let west: Double
        /// The longitude of the eastern edge.
        public let east: Double

        /// The middle of the cell.
        public var center: Coordinate {
            Coordinate(checkedLatitude: (south + north) / 2, longitude: (west + east) / 2)
        }

        /// How many degrees of latitude the cell spans.
        var height: Double {
            north - south
        }

        /// How many degrees of longitude the cell spans.
        var width: Double {
            east - west
        }
    }

    /// The 32 characters a geohash is written in, in the order of their values.
    static let alphabet = Array("0123456789bcdefghjkmnpqrstuvwxyz")

    /// Each character's value, from 0 to 31.
    static let values: [Character: Int] = Dictionary(
        uniqueKeysWithValues: alphabet.enumerated().map { ($0.element, $0.offset) }
    )
}
