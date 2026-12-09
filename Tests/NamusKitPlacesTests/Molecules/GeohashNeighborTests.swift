import Foundation
import NamusKitTesting
import Testing
@testable import NamusKitPlaces

@Suite("Geohash neighbours, lengths and covering cells")
struct GeohashNeighborTests {
    // MARK: Neighbours

    @Test("A cell's neighbours are the published ones, in the order of the directions")
    func knownNeighbors() throws {
        let cell = try #require(Geohash(rawValue: "gcpuyph"))
        #expect(cell.neighbors.map(\.rawValue) == [
            "gcpuypk", "gcpuypm", "gcpuypj", "gcpuynv", "gcpuynu", "gcpuyng", "gcpuyp5", "gcpuyp7"
        ])
        #expect(cell.neighbor(.north)?.rawValue == "gcpuypk")
        #expect(cell.neighbor(.southWest)?.rawValue == "gcpuyng")
    }

    @Test("Neighbours agree with the classic lookup-table algorithm, for many random cells")
    func neighborsMatchTheLookupTables() {
        var random = SeededRandomNumberGenerator(seed: 11)
        let sides: [(Geohash.Direction, Character)] = [(.north, "n"), (.south, "s"), (.east, "e"), (.west, "w")]
        for _ in 0..<3_000 {
            let length = Int.random(in: 1...Geohash.maximumLength, using: &random)
            let text = String((0..<length).map { _ in Geohash.alphabet.randomElement(using: &random)! })
            let cell = Geohash(trusted: text)
            for (direction, side) in sides {
                guard let neighbor = cell.neighbor(direction) else { continue }
                #expect(neighbor.rawValue == LookupTables.adjacent(text, side), "\(text) \(direction)")
            }
        }
    }

    @Test("Going one way and back returns to the cell")
    func neighborsAreSymmetric() {
        var random = SeededRandomNumberGenerator(seed: 12)
        let opposites: [(Geohash.Direction, Geohash.Direction)] = [
            (.north, .south), (.east, .west), (.northEast, .southWest), (.northWest, .southEast)
        ]
        for _ in 0..<1_000 {
            let length = Int.random(in: 1...Geohash.maximumLength, using: &random)
            let cell = Geohash(GeohashTests.randomCoordinate(using: &random), length: length)
            for (way, back) in opposites {
                guard let there = cell.neighbor(way) else { continue }
                #expect(there.neighbor(back) == cell)
            }
        }
    }

    @Test("Each neighbour touches the cell and is of its length")
    func neighborsTouch() {
        var random = SeededRandomNumberGenerator(seed: 13)
        for _ in 0..<1_000 {
            let length = Int.random(in: 2...Geohash.maximumLength, using: &random)
            let cell = Geohash(GeohashTests.randomCoordinate(using: &random), length: length)
            let bounds = cell.bounds
            for neighbor in cell.neighbors {
                #expect(neighbor.length == length)
                #expect(neighbor != cell)
                let other = neighbor.bounds
                let touchesLatitude = other.south <= bounds.north && other.north >= bounds.south
                let wrapsEast = abs(abs(other.west - bounds.east) - 360) < 1e-9
                let wrapsWest = abs(abs(other.east - bounds.west) - 360) < 1e-9
                let touchesLongitude = other.west <= bounds.east && other.east >= bounds.west || wrapsEast || wrapsWest
                #expect(touchesLatitude && touchesLongitude, "\(cell.rawValue) \(neighbor.rawValue)")
            }
            #expect(Set(cell.neighbors).count == cell.neighbors.count)
        }
    }

    @Test("A cell next to a pole has no neighbours across it, and five in all")
    func poles() throws {
        let top = Geohash(coordinate(90, 10), length: 3)
        #expect(top.neighbor(.north) == nil)
        #expect(top.neighbor(.northEast) == nil)
        #expect(top.neighbor(.northWest) == nil)
        #expect(top.neighbors.count == 5)
        let bottom = Geohash(coordinate(-90, 10), length: 3)
        #expect(bottom.neighbor(.south) == nil)
        #expect(bottom.neighbors.count == 5)
    }

    @Test("Cells wrap around the 180th meridian")
    func dateline() {
        let east = Geohash(coordinate(10, 179.99), length: 4)
        let west = Geohash(coordinate(10, -179.99), length: 4)
        #expect(east.neighbor(.east) == west)
        #expect(west.neighbor(.west) == east)
    }

    // MARK: Lengths for a radius

    @Test("The length for a radius has cells at least that wide and high, and the next length doesn't", arguments: [
        1.0, 10, 100, 500, 1_000, 2_500, 5_000, 20_000, 100_000, 1_000_000
    ])
    func lengthForRadius(meters: Double) {
        let length = Geohash.length(covering: .meters(meters))
        let size = Geohash.cellSize(length: length)
        #expect(min(size.height, size.width) * Earth.metersPerDegree >= meters)
        if length < Geohash.maximumLength {
            let finer = Geohash.cellSize(length: length + 1)
            #expect(min(finer.height, finer.width) * Earth.metersPerDegree < meters)
        }
    }

    @Test("A wider radius never needs a longer geohash, and cells nearer a pole need a shorter one")
    func lengthIsMonotonic() {
        var previous = Geohash.maximumLength
        for meters in stride(from: 1.0, through: 3_000_000, by: 1_777) {
            let length = Geohash.length(covering: .meters(meters))
            #expect(length <= previous)
            previous = length
        }
        #expect(Geohash.length(covering: .kilometers(2), atLatitude: 70) < Geohash.length(covering: .kilometers(2)))
        #expect(Geohash.length(covering: .zero) == Geohash.maximumLength)
        #expect(Geohash.length(covering: .kilometers(10_000)) == 1)
        #expect(Geohash.length(covering: .meters(10), atLatitude: 90) == 1)
    }

    // MARK: Covering cells

    @Test("The covering cells start with the centre's, and every point within the radius is in one of them")
    func coveringCellsCoverTheCircle() {
        var random = SeededRandomNumberGenerator(seed: 21)
        for _ in 0..<200 {
            let center = coordinate(.random(in: -75...75, using: &random), .random(in: -180...180, using: &random))
            let radius = Distance.meters(.random(in: 5...50_000, using: &random))
            let cells = Geohash.cells(covering: Region(center: center, radius: radius))
            #expect(cells.first == Geohash(center, length: cells[0].length))
            // Up to nine, and a few that nearly touch when the cells are only just as wide as the radius.
            #expect(cells.count <= 25)
            #expect(Set(cells).count == cells.count)
            for _ in 0..<50 {
                let bearing = Double.random(in: 0..<(2 * .pi), using: &random)
                let reach = Double.random(in: 0...0.999, using: &random) * radius.meters
                let point = center.moved(north: reach * cos(bearing), east: reach * sin(bearing))
                guard center.distance(to: point) <= radius else { continue }
                #expect(cells.contains { $0.contains(point) }, "\(radius.meters) m")
            }
        }
    }

    @Test("Wide circles near the poles are covered too, up to the cells of one character")
    func coveringWideCirclesFarNorthAndSouth() {
        var random = SeededRandomNumberGenerator(seed: 22)
        for _ in 0..<150 {
            let center = coordinate(.random(in: -85...85, using: &random), .random(in: -180...180, using: &random))
            let radius = Distance.meters(exp(.random(in: log(1_000)...log(2_500_000), using: &random)))
            let cells = Geohash.cells(covering: Region(center: center, radius: radius))
            for _ in 0..<60 {
                let bearing = Double.random(in: 0..<(2 * .pi), using: &random)
                let reach = Double.random(in: 0...0.999, using: &random) * radius.meters
                let point = center.destination(meters: reach, bearing: bearing)
                #expect(cells.contains { $0.contains(point) }, "\(radius.meters) m at \(center.latitude)")
            }
        }
    }

    @Test("A cell the circle reaches across a meridian edge, poleward of the centre, is among the covering cells")
    func coveringReachesPolewardOfAnEdge() throws {
        let center = coordinate(60, 0)
        let inCell = coordinate(67.79, 45.5)
        let cell = try #require(Geohash(rawValue: "v"))
        #expect(cell.contains(inCell))
        #expect(center.distance(to: inCell) < .kilometers(2_350))
        #expect(Geohash.cells(covering: Region(center: center, radius: .kilometers(2_350))).contains(cell))
    }

    @Test("The distance to a cell is the distance to its nearest point, which no point of the cell beats")
    func distanceIsTheNearestPoints() {
        var random = SeededRandomNumberGenerator(seed: 23)
        for _ in 0..<300 {
            let length = Int.random(in: 1...4, using: &random)
            let cell = Geohash(GeohashTests.randomCoordinate(using: &random), length: length)
            let from = coordinate(.random(in: -85...85, using: &random), .random(in: -180...180, using: &random))
            let distance = cell.distance(from: from)
            let bounds = cell.bounds
            for _ in 0..<40 {
                let point = coordinate(
                    .random(in: bounds.south...bounds.north, using: &random),
                    .random(in: bounds.west...bounds.east, using: &random)
                )
                #expect(distance <= from.distance(to: point) + .meters(0.01), "\(cell.rawValue)")
            }
        }
    }

    @Test("Cells far outside the circle aren't among the covering cells")
    func coveringCellsAreNear() {
        let region = Region(center: Places.square, radius: .meters(500))
        for cell in Geohash.cells(covering: region) {
            #expect(cell.distance(from: region.center) <= region.radius + .meters(1))
        }
    }

    @Test("A circle around a pole is covered by a bounded number of cells")
    func coveringAPole() {
        let cells = Geohash.cells(covering: Region(center: coordinate(89.99, 0), radius: .kilometers(5)))
        #expect(cells.isEmpty == false)
        #expect(cells.count <= Geohash.maximumCoveringCells)
        #expect(cells.contains { $0.contains(coordinate(90, 120)) })
    }

    @Test("The distance from a point to a cell is zero inside and the shortest way across the 180th meridian")
    func distanceToCell() throws {
        let cell = try #require(Geohash(rawValue: "ezs42"))
        #expect(cell.distance(from: cell.center) == .zero)
        let west = Geohash(coordinate(0, -179.9), length: 3)
        #expect(west.distance(from: coordinate(0, 179.99)) < .kilometers(5))
    }
}

/// The classic geohash neighbour algorithm, by lookup tables, as an independent check on the kit's, which moves by a
/// cell's size from its centre. Every direction's row is [even length, odd length].
private enum LookupTables {
    static let neighbors: [Character: [String]] = [
        "n": ["p0r21436x8zb9dcf5h7kjnmqesgutwvy", "bc01fg45238967deuvhjyznpkmstqrwx"],
        "s": ["14365h7k9dcfesgujnmqp0r2twvyx8zb", "238967debc01fg45kmstqrwxuvhjyznp"],
        "e": ["bc01fg45238967deuvhjyznpkmstqrwx", "p0r21436x8zb9dcf5h7kjnmqesgutwvy"],
        "w": ["238967debc01fg45kmstqrwxuvhjyznp", "14365h7k9dcfesgujnmqp0r2twvyx8zb"]
    ]
    static let borders: [Character: [String]] = [
        "n": ["prxz", "bcfguvyz"],
        "s": ["028b", "0145hjnp"],
        "e": ["bcfguvyz", "prxz"],
        "w": ["0145hjnp", "028b"]
    ]

    static func adjacent(_ geohash: String, _ side: Character) -> String {
        let last = geohash.last!
        var parent = String(geohash.dropLast())
        let kind = geohash.count % 2
        if borders[side]![kind].contains(last), !parent.isEmpty {
            parent = adjacent(parent, side)
        }
        let row = Array(neighbors[side]![kind])
        let index = row.firstIndex(of: last)!
        return parent + String(Geohash.alphabet[index])
    }
}
