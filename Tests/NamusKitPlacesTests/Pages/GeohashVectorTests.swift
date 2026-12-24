import Foundation
import NamusKitTesting
import Testing
import NamusKitPlaces

/// The relay vectors' `geohash` area: what NamusKitPlaces makes of the points and cells a relay also reads, so a relay
/// encodes, bounds, finds neighbours, chains and covers as the kit does. The cases sit at latitudes from the equator to
/// near the North Pole, beside the North Pole itself, and across the 180th meridian; each case's `input.operation`
/// names what it checks.
struct GeohashVectorTests {
    /// A point the cases are made around, named for where it is.
    struct Sample: Sendable {
        let name: String
        let point: Coordinate
    }

    static let samples = [
        Sample(name: "equator", point: coordinate(0, 10)),
        Sample(name: "13-north", point: coordinate(13, 10)),
        Sample(name: "28-6-north", point: coordinate(28.6, 10)),
        Sample(name: "60-north", point: coordinate(60, 10)),
        Sample(name: "89-north", point: coordinate(89, 10)),
        Sample(name: "antimeridian", point: coordinate(13, 179.99))
    ]

    @Test func theGeohashAreaIsWhatTheKitMakes() throws {
        var cases = Self.samples.flatMap(Self.cases(around:))
        let pole = Geohash(coordinate(90, 10), length: 3)
        cases.append(Self.neighbors(of: pole, name: "neighbors-north-pole-length-3"))
        try RelayVectors.check(area: "geohash", cases)
    }

    /// The cases around one sample: its cells, the bounds and neighbours of one, chains, and coverings that fit the
    /// limit and some that don't.
    static func cases(around sample: Sample) -> [RelayVectors.Case] {
        let name = sample.name
        let point = sample.point
        var cases: [RelayVectors.Case] = []
        for length in [6, 9] {
            cases.append(RelayVectors.Case(
                "encode-\(name)-length-\(length)",
                input: PointInput(latitude: point.latitude, longitude: point.longitude, length: length),
                expect: CellExpect(cell: Geohash(point, length: length).rawValue)
            ))
        }
        let cell = Geohash(point, length: 6)
        let bounds = cell.bounds
        cases.append(RelayVectors.Case(
            "bounds-\(name)-length-6",
            input: CellInput(operation: "bounds", cell: cell.rawValue),
            expect: BoundsExpect(south: bounds.south, north: bounds.north, west: bounds.west, east: bounds.east)
        ))
        cases.append(neighbors(of: cell, name: "neighbors-\(name)-length-6"))
        let fine = Geohash(point, length: 9)
        for lengths in [3...6, 1...12] {
            cases.append(RelayVectors.Case(
                "chain-\(name)-lengths-\(lengths.lowerBound)-to-\(lengths.upperBound)",
                input: ChainInput(cell: fine.rawValue, shortest: lengths.lowerBound, longest: lengths.upperBound),
                expect: CellsExpect(cells: fine.chain(lengths: lengths).map(\.rawValue))
            ))
        }
        for radius in [1_000.0, 5_000] {
            for length in 4...6 {
                let region = Region(center: point, radius: .meters(radius))
                let limit = AreaCover.defaultBudget
                let cells = Geohash.cells(covering: region, length: length, limit: limit)
                cases.append(RelayVectors.Case(
                    "covering-\(name)-radius-\(Int(radius))-length-\(length)-limit-\(limit)",
                    input: CoveringInput(
                        latitude: point.latitude,
                        longitude: point.longitude,
                        radiusMeters: radius,
                        length: length,
                        limit: limit
                    ),
                    expect: CellsExpect(cells: cells?.map(\.rawValue))
                ))
            }
        }
        return cases
    }

    /// The case of `cell`'s neighbours, in the order north, north-east, east, south-east, south, south-west, west,
    /// north-west, leaving out any across a pole.
    static func neighbors(of cell: Geohash, name: String) -> RelayVectors.Case {
        RelayVectors.Case(
            name,
            input: CellInput(operation: "neighbors", cell: cell.rawValue),
            expect: CellsExpect(cells: cell.neighbors.map(\.rawValue))
        )
    }
}

/// A point and a length: `operation` is `encode`.
private struct PointInput: Encodable, Sendable {
    let operation = "encode"
    let latitude: Double
    let longitude: Double
    let length: Int
}

/// A cell: `operation` is `bounds` or `neighbors`.
private struct CellInput: Encodable, Sendable {
    let operation: String
    let cell: String
}

/// A cell and the lengths of its chain, both included: `operation` is `chain`.
private struct ChainInput: Encodable, Sendable {
    let operation = "chain"
    let cell: String
    let shortest: Int
    let longest: Int
}

/// A circle, the cells' length and the most cells: `operation` is `covering`.
private struct CoveringInput: Encodable, Sendable {
    let operation = "covering"
    let latitude: Double
    let longitude: Double
    let radiusMeters: Double
    let length: Int
    let limit: Int
}

/// One cell.
private struct CellExpect: Encodable, Sendable {
    let cell: String
}

/// A cell's edges, in degrees.
private struct BoundsExpect: Encodable, Sendable {
    let south: Double
    let north: Double
    let west: Double
    let east: Double
}

/// Cells in their order, or null for a covering that needs more than its limit.
private struct CellsExpect: Encodable, Sendable {
    let cells: [String]?

    enum CodingKeys: String, CodingKey {
        case cells
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        // Written as null rather than left out, so a reader tells "more than the limit" from a missing key.
        try container.encode(cells, forKey: .cells)
    }
}
