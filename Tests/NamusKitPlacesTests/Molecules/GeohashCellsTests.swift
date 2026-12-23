import Foundation
import NamusKitCore
@testable import NamusKitPlaces
import NamusKitTesting
import Testing

/// The cells a post is tagged with at several lengths, and the cells of a chosen length that cover an area, as a
/// search asks relays for them: relays match a tag's value exactly, so a post carries a cell at every length a reader
/// may ask with.
@Suite("Geohash cells at several lengths, and covering an area at one length")
struct GeohashCellsTests {
    // MARK: Tags at several lengths

    @Test("A coordinate's cells at several lengths are its geohash's prefixes, shortest first, each length once")
    func cellsAtSeveralLengths() {
        let cells = Geohash.cells(containing: Places.jutland, lengths: [6, 3, 4, 5, 4])
        #expect(cells.map(\.rawValue) == ["u4p", "u4pr", "u4pru", "u4pruy"])
    }

    @Test("Lengths no geohash has are left out")
    func impossibleLengthsAreLeftOut() {
        let cells = Geohash.cells(containing: Places.jutland, lengths: [0, -1, 2, 13])
        #expect(cells.map(\.rawValue) == ["u4"])
        #expect(Geohash.cells(containing: Places.jutland, lengths: []).isEmpty)
    }

    // MARK: Covering an area at one length

    @Test("A small circle in the middle of a cell is covered by that cell alone")
    func aCircleInsideOneCell() throws {
        let cell = try #require(Geohash(rawValue: "u4pru"))
        let cells = Geohash.cells(covering: Region(center: cell.center, radius: .meters(100)), length: 5, limit: 49)
        #expect(cells == [cell])
    }

    @Test("A circle reaching past a cell's corners takes its eight neighbours too, the centre's cell first")
    func aCircleReachingIntoNeighbours() throws {
        // On the equator a cell of 5 is 4.9 km square: from its middle, its corners are 3.5 km away, and the next
        // ring of cells 7.3 km.
        let cell = try #require(Geohash(rawValue: "s0000"))
        let cells = try #require(
            Geohash.cells(covering: Region(center: cell.center, radius: .kilometers(5)), length: 5, limit: 49)
        )
        #expect(cells.first == cell)
        #expect(Set(cells) == Set([cell] + cell.neighbors))
    }

    @Test("Every point within the radius is in a covering cell, each cell is there once and within the radius")
    func coveringCellsCoverTheCircle() throws {
        var random = SeededRandomNumberGenerator(seed: 44)
        for _ in 0..<200 {
            let center = coordinate(.random(in: -70...70, using: &random), .random(in: -180...180, using: &random))
            let radius = Distance.meters(.random(in: 50...30_000, using: &random))
            let length = Int.random(in: 3...6, using: &random)
            let region = Region(center: center, radius: radius)
            guard let cells = Geohash.cells(covering: region, length: length, limit: 2_000) else { continue }
            #expect(cells.first == Geohash(center, length: length))
            #expect(cells.allSatisfy { $0.length == length })
            #expect(Set(cells).count == cells.count)
            #expect(cells.allSatisfy { $0.distance(from: center) <= radius + .meters(1) })
            for _ in 0..<50 {
                let bearing = Double.random(in: 0..<(2 * .pi), using: &random)
                let reach = Double.random(in: 0...0.999, using: &random) * radius.meters
                let point = center.moved(north: reach * cos(bearing), east: reach * sin(bearing))
                guard center.distance(to: point) <= radius else { continue }
                #expect(cells.contains { $0.contains(point) }, "\(radius.meters) m at length \(length)")
            }
        }
    }

    @Test("An area that needs more cells than the limit gives none, so a caller can take a shorter length")
    func tooManyCellsGiveNone() {
        let region = Region(center: Places.station, radius: .kilometers(50))
        #expect(Geohash.cells(covering: region, length: 6, limit: 49) == nil)
        let coarser = Geohash.cells(covering: region, length: 3, limit: 49)
        #expect(coarser?.isEmpty == false)
        #expect((coarser?.count ?? .max) <= 49)
    }

    @Test("A length no geohash has covers nothing")
    func impossibleLengthCoversNothing() {
        let region = Region(center: Places.station, radius: .kilometers(1))
        #expect(Geohash.cells(covering: region, length: 0, limit: 49) == nil)
        #expect(Geohash.cells(covering: region, length: 13, limit: 49) == nil)
    }
}
