import Foundation
import Testing
@testable import NamusKitPlaces

// What the tests share: places by name, the points the geohash suites work around, coordinates moved by metres, and
// locations made in one line.

/// Places the tests use. None is anyone's: they're landmarks and round numbers.
enum Places {
    /// A railway station in London.
    static let station = coordinate(51.5308, -0.1238)
    /// A harbour landmark in Sydney, south of the equator and east of the prime meridian.
    static let square = coordinate(-33.8568, 151.2153)
    /// A point in the ocean on the equator and the prime meridian.
    static let nullIsland = coordinate(0, 0)
    /// The well-known example of the geohash "u4pruydqqvj".
    static let jutland = coordinate(57.64911, 10.40744)
}

/// A point the geohash suites, and the relay vectors they write, work around: round numbers, named for where they are.
struct GeohashSample: Sendable, CustomTestStringConvertible {
    /// The name a test's report shows, such as "13° north".
    let name: String
    /// The name in a relay vector case's name: lowercase words joined by hyphens, such as "13-north".
    let slug: String
    /// Where it is.
    let point: Coordinate

    var testDescription: String { name }

    static let equator = GeohashSample(name: "the equator", slug: "equator", point: coordinate(0, 10))
    static let north13 = GeohashSample(name: "13° north", slug: "13-north", point: coordinate(13, 10))
    static let north28 = GeohashSample(name: "28.6° north", slug: "28-6-north", point: coordinate(28.6, 10))
    static let north60 = GeohashSample(name: "60° north", slug: "60-north", point: coordinate(60, 10))
    static let north89 = GeohashSample(name: "89° north", slug: "89-north", point: coordinate(89, 10))
    /// South of the equator and west of the prime meridian, where latitudes and longitudes are both negative.
    static let southWest = GeohashSample(
        name: "33.9° south, 70° west",
        slug: "33-9-south-70-west",
        point: coordinate(-33.9, -70)
    )
    static let antimeridian = GeohashSample(
        name: "the 180th meridian",
        slug: "antimeridian",
        point: coordinate(13, 179.99)
    )

    /// Every sample, in the order the relay vectors keep their cases.
    static let all = [equator, north13, north28, north60, north89, southWest, antimeridian]
}

/// A coordinate from numbers the test knows are in range.
func coordinate(_ latitude: Double, _ longitude: Double) -> Coordinate {
    guard let coordinate = Coordinate(latitude: latitude, longitude: longitude) else {
        preconditionFailure("A test coordinate is out of range: \(latitude), \(longitude)")
    }
    return coordinate
}

/// A location at `coordinate`, `accuracy` metres either way, at `date`.
func location(_ coordinate: Coordinate, accuracy: Double = 10, at date: Date) -> Location {
    Location(coordinate: coordinate, accuracy: .meters(accuracy), date: date)
}

extension Coordinate {
    /// The coordinate `north` metres north and `east` metres east of this one, near enough for tests away from the
    /// poles, across the 180th meridian if it gets there.
    func moved(north: Double = 0, east: Double = 0) -> Coordinate {
        let latitude = self.latitude + north / Earth.metersPerDegree
        let longitude = self.longitude + east / (Earth.metersPerDegree * cos(self.latitude * .pi / 180))
        return coordinate(latitude, remainder(longitude, 360))
    }

    /// The coordinate `meters` from this one along the great circle that sets off at `bearing`, in radians clockwise
    /// from north: exact on the kit's sphere, near the poles too.
    func destination(meters: Double, bearing: Double) -> Coordinate {
        let angle = meters / Earth.meanRadius
        let latitude1 = latitude * .pi / 180
        let latitude2 = asin(sin(latitude1) * cos(angle) + cos(latitude1) * sin(angle) * cos(bearing))
        let longitude2 = longitude * .pi / 180 + atan2(
            sin(bearing) * sin(angle) * cos(latitude1),
            cos(angle) - sin(latitude1) * sin(latitude2)
        )
        return coordinate(latitude2 * 180 / .pi, remainder(longitude2 * 180 / .pi, 360))
    }
}

/// The date every test clock starts at: 1 January 2026, 00:00 UTC, as NamusKitTesting's `ManualClock` has it.
let testStartDate = Date(timeIntervalSince1970: 1_767_225_600)
