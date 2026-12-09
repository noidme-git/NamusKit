import Foundation
@testable import NamusKitPlaces

// What the tests share: places by name, coordinates moved by metres, and locations made in one line.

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
