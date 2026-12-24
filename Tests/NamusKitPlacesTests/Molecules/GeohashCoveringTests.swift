import Foundation
import NamusKitTesting
import Testing
@testable import NamusKitPlaces

/// A cell's chain of parents, the cells of a chosen length that cover an area, and how far a cell's points can be from
/// its centre, at latitudes from the equator to near the North Pole and across the 180th meridian. Relays match a cell
/// exactly, so a post files itself under a chain, and a reader asks for the cells of one length that cover its area.
@Suite("Geohash chains, coverings at a chosen length, and half-diagonals")
struct GeohashCoveringTests {
    /// A point the suite works around, named for where it is.
    struct Sample: Sendable, CustomTestStringConvertible {
        let name: String
        let point: Coordinate

        var testDescription: String { name }
    }

    static let samples = [
        Sample(name: "the equator", point: coordinate(0, 10)),
        Sample(name: "13° north", point: coordinate(13, 10)),
        Sample(name: "28.6° north", point: coordinate(28.6, 10)),
        Sample(name: "60° north", point: coordinate(60, 10)),
        Sample(name: "89° north", point: coordinate(89, 10)),
        Sample(name: "the 180th meridian", point: coordinate(13, 179.99))
    ]

    // MARK: Chains

    @Test("A chain is the cell's parents at the lengths asked for, coarsest first, each a prefix of the next",
          arguments: samples)
    func chainIsCoarsestFirstAndPrefixes(_ sample: Sample) {
        let cell = Geohash(sample.point, length: 9)
        let chain = cell.chain(lengths: 3...9)
        #expect(chain.map(\.length) == Array(3...9))
        #expect(chain == (3...9).map { Geohash(sample.point, length: $0) })
        #expect(zip(chain, chain.dropFirst()).allSatisfy { coarser, finer in coarser.contains(finer) })
        #expect(chain.last == cell)
    }

    @Test("The well-known example's chain is the prefixes of its name")
    func chainOfTheWellKnownExample() throws {
        let cell = try #require(Geohash(rawValue: "u4pruydqqvj"))
        #expect(cell.chain(lengths: 3...6).map(\.rawValue) == ["u4p", "u4pr", "u4pru", "u4pruy"])
    }

    @Test("A chain leaves out lengths longer than the cell's, and lengths no geohash has", arguments: samples)
    func chainLeavesOutLongerLengths(_ sample: Sample) {
        let cell = Geohash(sample.point, length: 5)
        #expect(cell.chain(lengths: 3...8).map(\.length) == [3, 4, 5])
        #expect(cell.chain(lengths: 3...8).last == cell)
        #expect(cell.chain(lengths: 6...8).isEmpty)
        #expect(cell.chain(lengths: -1...2).map(\.length) == [1, 2])
    }

    // MARK: Coverings at a chosen length

    @Test("Every point within the radius is in a cell of the covering, at each length that fits", arguments: samples)
    func coveringAtLengthHoldsEveryPointWithinTheRadius(_ sample: Sample) {
        var random = SeededRandomNumberGenerator(seed: 31)
        var checked = 0
        for length in 3...6 {
            for radius in [Distance.meters(100), .kilometers(1), .kilometers(5)] {
                let region = Region(center: sample.point, radius: radius)
                guard let cells = Geohash.cells(covering: region, length: length, limit: 2_000) else { continue }
                checked += 1
                let held = Set(cells)
                #expect(held.count == cells.count)
                #expect(cells.first == Geohash(sample.point, length: length))
                #expect(cells.allSatisfy { $0.length == length })
                // Points on the circle's edge, all the way round, and points scattered inside it.
                let edge = (0..<72).map { step in (bearing: Double(step) * .pi / 36, reach: 0.999) }
                let inside = (0..<72).map { _ in
                    (bearing: Double.random(in: 0..<(2 * .pi), using: &random),
                     reach: Double.random(in: 0...1, using: &random).squareRoot() * 0.999)
                }
                for (bearing, reach) in edge + inside {
                    let point = sample.point.destination(meters: reach * radius.meters, bearing: bearing)
                    #expect(held.contains(Geohash(point, length: length)), "\(radius.meters) m at length \(length)")
                }
            }
        }
        #expect(checked >= 4)
    }

    @Test("A covering is the same for equal areas, starts at the centre's cell and grows through neighbours",
          arguments: samples)
    func coveringIsDeterministic(_ sample: Sample) throws {
        let region = Region(center: sample.point, radius: .kilometers(3))
        let decoded = try JSONDecoder().decode(Region.self, from: JSONEncoder().encode(region))
        let cells = try #require(Geohash.cells(covering: region, length: 5, limit: 2_000))
        #expect(Geohash.cells(covering: decoded, length: 5, limit: 2_000) == cells)
        #expect(cells.first == Geohash(sample.point, length: 5))
        var earlier: Set = [cells[0]]
        for cell in cells.dropFirst() {
            #expect(cell.neighbors.contains { earlier.contains($0) })
            earlier.insert(cell)
        }
    }

    @Test("A covering that needs more cells than the limit gives nil, and one that needs just the limit is whole",
          arguments: samples)
    func overLimitGivesNil(_ sample: Sample) throws {
        let region = Region(center: sample.point, radius: .kilometers(1))
        let whole = try #require(Geohash.cells(covering: region, length: 6, limit: 5_000))
        #expect(whole.count > 1)
        #expect(Geohash.cells(covering: region, length: 6, limit: whole.count) == whole)
        #expect(Geohash.cells(covering: region, length: 6, limit: whole.count - 1) == nil)
        #expect(Geohash.cells(covering: region, length: 6, limit: 0) == nil)
        // The limit is ``Geohash/maximumCoveringCells`` unless a caller gives one.
        let wide = Region(center: sample.point, radius: .kilometers(50))
        #expect(Geohash.cells(covering: wide, length: 6) == nil)
    }

    @Test("A small circle in the middle of a cell is covered by that cell alone")
    func aCircleInsideOneCell() throws {
        let cell = try #require(Geohash(rawValue: "u4pru"))
        #expect(Geohash.cells(covering: Region(center: cell.center, radius: .meters(100)), length: 5) == [cell])
    }

    @Test("A length no geohash has covers nothing")
    func impossibleLengthCoversNothing() {
        let region = Region(center: Places.station, radius: .kilometers(1))
        #expect(Geohash.cells(covering: region, length: 0) == nil)
        #expect(Geohash.cells(covering: region, length: 13) == nil)
    }

    // MARK: Today's covering

    /// An area and the cells ``Geohash/cells(covering:)`` gave for it before the coverings at a chosen length shared
    /// its search: around a cell's centre, a radius past the cell's corners and short of the next ring, the cell and
    /// its neighbours in the order of the directions, as the classic lookup tables give them; near the pole, where
    /// cells are slivers, the few the circle reaches.
    struct Golden: Sendable, CustomTestStringConvertible {
        let name: String
        let center: Coordinate
        let radius: Distance
        let cells: [String]

        var testDescription: String { name }

        init(_ name: String, around cell: String, radius: Distance, _ cells: [String]) {
            self.name = name
            // A golden's cell is a literal geohash, so it always reads.
            center = Geohash(trusted: cell).center
            self.radius = radius
            self.cells = cells
        }

        init(_ name: String, at center: Coordinate, radius: Distance, _ cells: [String]) {
            self.name = name
            self.center = center
            self.radius = radius
            self.cells = cells
        }
    }

    static let goldens = [
        Golden("the equator", around: "s0p05", radius: .kilometers(4), [
            "s0p05", "s0p07", "s0p0k", "s0p0h", "kpzpu", "kpzpg", "kpzpf", "s0p04", "s0p06"
        ]),
        Golden("13° north", around: "s4r1g", radius: .kilometers(4), [
            "s4r1g", "s4r45", "s4r4h", "s4r1u", "s4r1s", "s4r1e", "s4r1d", "s4r1f", "s4r44"
        ]),
        Golden("28.6° north", around: "sjp4e", radius: .kilometers(4), [
            "sjp4e", "sjp4g", "sjp4u", "sjp4s", "sjp4k", "sjp47", "sjp46", "sjp4d", "sjp4f"
        ]),
        Golden("60° north", around: "u4xj", radius: .kilometers(15), [
            "u4xj", "u4xn", "u4xq", "u4xm", "u4xk", "u4xh", "u4wu", "u4wv", "u4wy"
        ]),
        Golden("89° north", at: coordinate(89, 10), radius: .kilometers(20), ["up", "ur", "gz"]),
        Golden("the 180th meridian", around: "xfrcz", radius: .kilometers(4), [
            "xfrcz", "xfrfp", "84240", "8421b", "84218", "xfrcx", "xfrcw", "xfrcy", "xfrfn"
        ])
    ]

    @Test("Today's covering keeps its cells and their order, and is the covering at the length it picks",
          arguments: goldens)
    func todaysCoveringIsUnchanged(_ golden: Golden) {
        let region = Region(center: golden.center, radius: golden.radius)
        let cells = Geohash.cells(covering: region)
        #expect(cells.map(\.rawValue) == golden.cells)
        let length = Geohash.length(covering: golden.radius, atLatitude: golden.center.latitude)
        #expect(Geohash.cells(covering: region, length: length) == cells)
    }

    // MARK: Half-diagonals

    @Test("A cell's half-diagonal is the accuracy a location coarsened to the cell gets, and no point of it is farther",
          arguments: samples)
    func halfDiagonalMatchesCoarsening(_ sample: Sample) throws {
        var random = SeededRandomNumberGenerator(seed: 32)
        for precision in [LocationPrecision.district, .neighborhood] {
            let cell = Geohash(sample.point, length: try #require(precision.geohashLength))
            let measured = Location(coordinate: sample.point, accuracy: .meters(1), date: testStartDate)
            #expect(measured.coarsened(to: precision).accuracy == cell.halfDiagonal)
            let bounds = cell.bounds
            let corners = [
                coordinate(bounds.north, bounds.east), coordinate(bounds.north, bounds.west),
                coordinate(bounds.south, bounds.east), coordinate(bounds.south, bounds.west)
            ]
            #expect(corners.contains { cell.center.distance(to: $0) == cell.halfDiagonal })
            for _ in 0..<200 {
                let point = coordinate(
                    .random(in: bounds.south...bounds.north, using: &random),
                    .random(in: bounds.west...bounds.east, using: &random)
                )
                #expect(cell.center.distance(to: point) <= cell.halfDiagonal + .meters(0.001))
            }
        }
    }

    @Test("At the equator a cell's half-diagonal is half its square's diagonal")
    func halfDiagonalAtTheEquator() throws {
        // Cells of 5 and 6 at the equator are 0.0439° square and 0.0110° by 0.0055°: on a sphere of the Earth's mean
        // radius, 4,886.6 m square and 1,221.6 m by 610.8 m.
        let five = try #require(Geohash(rawValue: "s0p05"))
        let six = try #require(Geohash(rawValue: "s0p058"))
        #expect(abs(five.halfDiagonal.meters - 3_455.3) < 1)
        #expect(abs(six.halfDiagonal.meters - 682.9) < 1)
    }
}
