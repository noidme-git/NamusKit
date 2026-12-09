import Foundation
import NamusKitTesting
import Testing
@testable import NamusKitPlaces

@Suite("Geohash encoding and decoding")
struct GeohashTests {
    // MARK: Known values

    @Test("Coordinates encode to the published geohashes")
    func knownEncodings() {
        #expect(Geohash(Places.jutland, length: 11).rawValue == "u4pruydqqvj")
        #expect(Geohash(coordinate(42.6, -5.6), length: 5).rawValue == "ezs42")
        #expect(Geohash(Places.nullIsland, length: 1).rawValue == "s")
        #expect(Geohash(coordinate(-90, -180), length: 4).rawValue == "0000")
        #expect(Geohash(coordinate(90, 180), length: 4).rawValue == "zzzz")
    }

    @Test("A geohash decodes to its published bounds")
    func knownBounds() throws {
        let bounds = try #require(Geohash(rawValue: "ezs42")).bounds
        #expect(bounds == Geohash.Bounds(south: 42.5830078125, north: 42.626953125, west: -5.625, east: -5.5810546875))
        let center = try #require(Geohash(rawValue: "ezs42")).center
        #expect(center.latitude == (42.5830078125 + 42.626953125) / 2)
        #expect(center.longitude == (-5.625 + -5.5810546875) / 2)
    }

    @Test("The cell sizes match the table", arguments: [
        (1, 45.0, 45.0), (2, 5.625, 11.25), (5, 0.0439453125, 0.0439453125), (6, 0.0054931640625, 0.010986328125)
    ])
    func cellSizes(length: Int, height: Double, width: Double) {
        let size = Geohash.cellSize(length: length)
        #expect(size.height == height)
        #expect(size.width == width)
    }

    // MARK: Reading

    @Test("Reading takes the geohash alphabet in either case, from 1 to 12 characters")
    func reading() throws {
        #expect(try #require(Geohash(rawValue: "GCPVJ")).rawValue == "gcpvj")
        #expect(Geohash(rawValue: "0123456789bcdefghjkmnpqrstuvwxyz".prefix(12).description) != nil)
        for invalid in ["", "abc", "gcpvi", "gcpvl", "gcpvo", "gcp vj", "gcpvj0123456789", "ü", "gc-pv"] {
            #expect(Geohash(rawValue: invalid) == nil, "\(invalid)")
        }
    }

    @Test("A geohash encodes as its string, and refuses one that isn't a geohash")
    func coding() throws {
        let geohash = try #require(Geohash(rawValue: "u4pru"))
        let data = try JSONEncoder().encode(geohash)
        #expect(String(bytes: data, encoding: .utf8) == #""u4pru""#)
        #expect(try JSONDecoder().decode(Geohash.self, from: data) == geohash)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(Geohash.self, from: Data(#""aaa""#.utf8)) }
    }

    // MARK: Properties, over many random coordinates

    @Test("A coordinate is inside the bounds of every geohash it encodes to")
    func encodedCellsContainTheCoordinate() {
        var random = SeededRandomNumberGenerator(seed: 1)
        for _ in 0..<2_000 {
            let point = Self.randomCoordinate(using: &random)
            let length = Int.random(in: 1...Geohash.maximumLength, using: &random)
            let geohash = Geohash(point, length: length)
            let bounds = geohash.bounds
            #expect(geohash.length == length)
            #expect((bounds.south...bounds.north).contains(point.latitude))
            #expect((bounds.west...bounds.east).contains(point.longitude))
            #expect(geohash.contains(point))
        }
    }

    @Test("A cell's centre encodes back to the cell")
    func centersRoundTrip() {
        var random = SeededRandomNumberGenerator(seed: 2)
        for _ in 0..<2_000 {
            let length = Int.random(in: 1...Geohash.maximumLength, using: &random)
            let geohash = Geohash(Self.randomCoordinate(using: &random), length: length)
            #expect(Geohash(geohash.center, length: length) == geohash)
        }
    }

    @Test("A shorter geohash of a coordinate starts every longer one, and is its parent's chain")
    func prefixes() throws {
        var random = SeededRandomNumberGenerator(seed: 3)
        for _ in 0..<500 {
            let point = Self.randomCoordinate(using: &random)
            let full = Geohash(point, length: Geohash.maximumLength)
            var cell: Geohash? = full
            for length in stride(from: Geohash.maximumLength, through: 1, by: -1) {
                let shorter = Geohash(point, length: length)
                #expect(full.rawValue.hasPrefix(shorter.rawValue))
                #expect(cell == shorter)
                #expect(shorter.contains(full))
                cell = cell?.parent
            }
            #expect(cell == nil)
        }
    }

    @Test("Cells of one length don't overlap: a cell contains no other of its length")
    func cellsOfOneLengthAreApart() throws {
        let cell = try #require(Geohash(rawValue: "gcpvj"))
        let sibling = try #require(Geohash(rawValue: "gcpvk"))
        #expect(cell.contains(sibling) == false)
        #expect(cell.contains(cell))
        #expect(cell.contains(sibling.center) == false)
    }

    static func randomCoordinate(using random: inout SeededRandomNumberGenerator) -> Coordinate {
        coordinate(.random(in: -90...90, using: &random), .random(in: -180...180, using: &random))
    }
}
