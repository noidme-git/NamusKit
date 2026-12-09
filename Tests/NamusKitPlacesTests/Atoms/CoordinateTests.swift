import Foundation
import NamusKitTesting
import Testing
@testable import NamusKitPlaces

@Suite("Coordinates, distances and locations")
struct CoordinateTests {
    // MARK: Coordinates

    @Test("A coordinate takes the whole range, edges included", arguments: [
        (-90.0, -180.0), (90.0, 180.0), (0.0, 0.0), (51.5308, -0.1238), (-33.8568, 151.2153)
    ])
    func validCoordinates(latitude: Double, longitude: Double) throws {
        let coordinate = try #require(Coordinate(latitude: latitude, longitude: longitude))
        #expect(coordinate.latitude == latitude)
        #expect(coordinate.longitude == longitude)
    }

    @Test("Numbers out of range or not finite make no coordinate", arguments: [
        (90.000_001, 0.0), (-90.5, 0.0), (0.0, 180.000_001), (0.0, -181.0),
        (Double.nan, 0.0), (0.0, Double.nan), (Double.infinity, 0.0), (0.0, -Double.infinity)
    ])
    func invalidCoordinates(latitude: Double, longitude: Double) {
        #expect(Coordinate(latitude: latitude, longitude: longitude) == nil)
    }

    @Test("A coordinate decodes what it encodes, and refuses one out of range")
    func coordinateCoding() throws {
        let data = try JSONEncoder().encode(Places.station)
        #expect(try JSONDecoder().decode(Coordinate.self, from: data) == Places.station)

        let outOfRange = Data(#"{"latitude": 91, "longitude": 0}"#.utf8)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(Coordinate.self, from: outOfRange) }
    }

    // MARK: Distances between coordinates

    @Test("The distance between two places is the great-circle distance")
    func knownDistances() {
        // The station to Notre-Dame in Paris: 345.89 km on the sphere, worked out independently.
        let paris = coordinate(48.8530, 2.3499)
        let londonParis = Places.station.distance(to: paris)
        #expect(abs(londonParis.kilometers - 345.888) < 0.01)
        // A quarter of the way round the equator.
        let quarter = Places.nullIsland.distance(to: coordinate(0, 90))
        #expect(abs(quarter.meters - Earth.meanRadius * .pi / 2) < 0.001)
        // Pole to pole.
        let poles = coordinate(90, 0).distance(to: coordinate(-90, 0))
        #expect(abs(poles.meters - Earth.meanRadius * .pi) < 0.001)
    }

    @Test("Distance is zero to itself, the same both ways, and crosses the 180th meridian the short way")
    func distanceProperties() {
        var random = SeededRandomNumberGenerator(seed: 7)
        for _ in 0..<500 {
            let one = coordinate(.random(in: -90...90, using: &random), .random(in: -180...180, using: &random))
            let two = coordinate(.random(in: -90...90, using: &random), .random(in: -180...180, using: &random))
            #expect(one.distance(to: one) == .zero)
            #expect(abs(one.distance(to: two).meters - two.distance(to: one).meters) < 1e-6)
            #expect(one.distance(to: two).meters <= Earth.meanRadius * .pi + 1e-6)
        }
        let across = coordinate(0, 179.999).distance(to: coordinate(0, -179.999))
        #expect(abs(across.meters - 222.39) < 0.01)
    }

    @Test("Moving a coordinate by metres moves it that far")
    func movedFixture() {
        let moved = Places.square.moved(north: 300, east: 400)
        #expect(abs(Places.square.distance(to: moved).meters - 500) < 1)
    }

    // MARK: Distance values

    @Test("Distances convert, compare, add and scale")
    func distanceArithmetic() {
        #expect(Distance.kilometers(1.5) == .meters(1_500))
        #expect(Distance.meters(2_500).kilometers == 2.5)
        #expect(Distance.meters(10) < .meters(11))
        #expect(Distance.meters(10) + .meters(5) == .meters(15))
        #expect(Distance.meters(10) - .meters(15) == .meters(-5))
        #expect(Distance.meters(10) * 3 == .meters(30))
        #expect(Distance.zero == .meters(0))
        #expect(Distance.kilometers(2).measurement == Measurement(value: 2_000, unit: UnitLength.meters))
    }

    @Test("A distance encodes as a plain number of metres")
    func distanceCoding() throws {
        let data = try JSONEncoder().encode(Distance.meters(150))
        #expect(String(bytes: data, encoding: .utf8) == "150")
        #expect(try JSONDecoder().decode(Distance.self, from: data) == .meters(150))
    }

    // MARK: Locations

    @Test("A location decodes what it encodes, and refuses a negative or endless accuracy")
    func locationCoding() throws {
        let original = location(Places.station, accuracy: 12.5, at: testStartDate)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        #expect(try decoder.decode(Location.self, from: encoder.encode(original)) == original)

        for accuracy in ["-1", "1e400"] {
            let json = #"{"coordinate": {"latitude": 1, "longitude": 2}, "accuracy": \#(accuracy), "date": 0}"#
            #expect(throws: (any Error).self) { try decoder.decode(Location.self, from: Data(json.utf8)) }
        }
    }
}
