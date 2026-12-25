import Foundation
import NamusKitTesting
import Testing
@testable import NamusKitPlaces

/// The cells an area query asks for: made from where the reader is so that the relay learns only their cell at the
/// snapping length, of the finest length that fits the budget, and holding the whole circle around the true position.
@Suite("Area covers: the cells an area query asks for")
struct AreaCoverTests {
    /// The geohash samples the covers are checked around: north and south of the equator, east and west of the prime
    /// meridian.
    static let samples = [GeohashSample.north13, .north28, .southWest]
    static let radii: [Distance] = [.kilometers(1), .kilometers(5), .kilometers(50)]

    /// Two points just inside opposite corners of `cell`.
    static func opposite(cornersOf cell: Geohash) -> (southWest: Coordinate, northEast: Coordinate) {
        let bounds = cell.bounds
        return (
            coordinate(bounds.south + bounds.height * 0.01, bounds.west + bounds.width * 0.01),
            coordinate(bounds.north - bounds.height * 0.01, bounds.east - bounds.width * 0.01)
        )
    }

    @Test("Two positions in one cell of the snapping length give the same cover", arguments: samples, radii)
    func twoPositionsInOneCellGiveTheSameCover(_ sample: GeohashSample, radius: Distance) {
        let cell = Geohash(sample.point, length: 6)
        let corners = Self.opposite(cornersOf: cell)
        let cover = AreaCover(Region(center: corners.southWest, radius: radius))
        #expect(cover.isEverywhere == false)
        #expect(AreaCover(Region(center: corners.northEast, radius: radius)) == cover)
        #expect(AreaCover(Region(center: cell.center, radius: radius)) == cover)
    }

    @Test("A cover holds every point within the radius of the true position, wherever in its cell that is",
          arguments: samples, radii)
    func coverHoldsTheTrueCircle(_ sample: GeohashSample, radius: Distance) throws {
        let cell = Geohash(sample.point, length: 6)
        let bounds = cell.bounds
        let corners = [
            coordinate(bounds.north - bounds.height * 0.001, bounds.east - bounds.width * 0.001),
            coordinate(bounds.north - bounds.height * 0.001, bounds.west + bounds.width * 0.001),
            coordinate(bounds.south + bounds.height * 0.001, bounds.east - bounds.width * 0.001),
            coordinate(bounds.south + bounds.height * 0.001, bounds.west + bounds.width * 0.001)
        ]
        for position in corners {
            let cover = AreaCover(Region(center: position, radius: radius))
            let length = try #require(cover.length)
            let held = Set(cover.cells)
            for step in 0..<72 {
                let point = position.destination(meters: radius.meters * 0.999, bearing: Double(step) * .pi / 36)
                #expect(held.contains(Geohash(point, length: length)), "\(radius.meters) m, step \(step)")
            }
        }
    }

    /// A radius at a latitude and the length the cover takes for it, as the area-query design works them out from
    /// the cells' sizes, at a budget of 40.
    struct Row: Sendable, CustomTestStringConvertible {
        let latitude: Double
        let radius: Distance
        let length: Int

        var testDescription: String { "\(radius.kilometers) km at \(latitude)°" }
    }

    static let rows = [
        Row(latitude: 13, radius: .kilometers(1), length: 6),
        Row(latitude: 13, radius: .kilometers(5), length: 5),
        Row(latitude: 13, radius: .kilometers(13), length: 5),
        Row(latitude: 13, radius: .kilometers(50), length: 4),
        Row(latitude: 13, radius: .kilometers(300), length: 3),
        Row(latitude: 28.6, radius: .kilometers(1), length: 6),
        Row(latitude: 28.6, radius: .kilometers(5), length: 5),
        Row(latitude: 28.6, radius: .kilometers(50), length: 4),
        Row(latitude: 28.6, radius: .kilometers(300), length: 3)
    ]

    @Test("A cover takes the finest length whose cells fit the budget", arguments: rows)
    func finestLengthWithinBudget(_ row: Row) {
        let region = Region(center: coordinate(row.latitude, 10), radius: row.radius)
        let cover = AreaCover(region)
        #expect(cover.length == row.length)
        #expect(cover.cells.count <= AreaCover.defaultBudget)
        #expect(cover.cells.allSatisfy { $0.length == row.length })
        // Just enough budget keeps the length; one cell less takes a coarser one, or everywhere.
        #expect(AreaCover(region, budget: cover.cells.count) == cover)
        #expect((AreaCover(region, budget: cover.cells.count - 1).length ?? 0) < row.length)
    }

    @Test("Past the coarsest length a cover is everywhere: no cells at all")
    func pastTheCoarsestIsEverywhere() {
        let here = coordinate(13, 10)
        let far = AreaCover(Region(center: here, radius: .kilometers(1_000)))
        #expect(far == .everywhere)
        #expect(far.isEverywhere)
        #expect(far.cells.isEmpty)
        #expect(far.length == nil)
        #expect(AreaCover(Region(center: here, radius: .kilometers(50)), lengths: 5...6) == .everywhere)
        #expect(AreaCover(Region(center: here, radius: .kilometers(1)), budget: 0) == .everywhere)
        #expect(AreaCover.everywhere.contains(AreaScope(here, lengths: 3...6)))
    }

    @Test("Snapping to a coarser cell gives one cover for its whole area, where a finer one tells its parts apart")
    func snappingCoarserRevealsLess() {
        let district = Geohash(coordinate(13, 10), length: 5)
        let corners = Self.opposite(cornersOf: district)
        #expect(Geohash(corners.southWest, length: 6) != Geohash(corners.northEast, length: 6))
        let southWest = Region(center: corners.southWest, radius: .kilometers(2))
        let northEast = Region(center: corners.northEast, radius: .kilometers(2))
        #expect(AreaCover(southWest) != AreaCover(northEast))
        #expect(AreaCover(southWest, snappingTo: 5) == AreaCover(northEast, snappingTo: 5))
        #expect(AreaCover(southWest, snappingTo: 5).cells.count > AreaCover(southWest).cells.count)
    }

    @Test("Adding parents adds each cell's parents at the lengths asked for, each once, after the cells")
    func addingParentsAddsEachOnce() throws {
        let cell = try #require(Geohash(rawValue: "s4r1g0"))
        let cover = AreaCover(cells: [cell] + cell.neighbors)
        let widened = cover.addingParents(lengths: 3...5)
        #expect(Array(widened.cells.prefix(9)) == cover.cells)
        #expect(widened.cells.dropFirst(9).map(\.rawValue) == ["s4r", "s4r1", "s4r1g", "s4r1e", "s4r1d", "s4r1f"])
        #expect(widened.length == 6)
        #expect(widened.addingParents(lengths: 3...5) == widened)
        #expect(cover.addingParents(lengths: 7...9) == cover)
        #expect(AreaCover.everywhere.addingParents(lengths: 3...5) == .everywhere)
    }

    @Test("A cover holds a scope when any of the scope's cells is one of its own")
    func containsUsesAnyCell() throws {
        let cover = AreaCover(cells: [try #require(Geohash(rawValue: "u4pru"))])
        let filedFinely = AreaScope(Places.jutland, lengths: 3...6)
        let filedCoarsely = AreaScope(Places.jutland, lengths: 3...4)
        #expect(cover.contains(filedFinely))
        #expect(cover.contains(filedCoarsely) == false)
        #expect(cover.addingParents(lengths: 3...4).contains(filedCoarsely))
        #expect(cover.contains(AreaScope(Places.station, lengths: 3...6)) == false)
    }

    @Test("A cover of given cells keeps them in their order, each once; none at all is everywhere")
    func exactCellsKeepTheirOrderOnce() throws {
        let one = try #require(Geohash(rawValue: "u4pru"))
        let two = try #require(Geohash(rawValue: "u4p"))
        let cover = AreaCover(cells: [one, two, one])
        #expect(cover.cells == [one, two])
        #expect(cover.length == 5)
        #expect(AreaCover(cells: []) == .everywhere)
    }
}
