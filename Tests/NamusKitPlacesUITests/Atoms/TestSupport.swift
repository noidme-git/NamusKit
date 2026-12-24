import Foundation
import NamusKitCore
import NamusKitPlaces
@testable import NamusKitPlacesUI

// The places the tests use. Coordinates are made up for the tests; the log tests check that none of their digits, nor
// any geohash of them, reaches a log.

enum Spot {
    /// A point in a city, away from any pole or the 180th meridian.
    static let home = Coordinate(latitude: 51.507_412, longitude: -0.127_758)!
    /// About 2.3 km north-east of ``home``.
    static let cafe = Coordinate(latitude: 51.523_771, longitude: -0.108_211)!
    /// About 40 km away from ``home``.
    static let farAway = Coordinate(latitude: 51.752_021, longitude: -1.257_726)!
    /// Next to the North Pole, where cells are slivers.
    static let pole = Coordinate(latitude: 89.99, longitude: 10)!

    /// Text that would give a spot away in a log: its coordinates' leading digits, and its geohashes of 4 to 9
    /// characters.
    static func giveaways(_ coordinates: [Coordinate] = [home, cafe, farAway]) -> [String] {
        coordinates.flatMap { coordinate in
            [
                String(format: "%.3f", coordinate.latitude),
                String(format: "%.3f", coordinate.longitude)
            ] + (4...9).map { Geohash(coordinate, length: $0).rawValue }
        }
    }
}

/// A location at `coordinate`, measured to `accuracy`, dated `date`.
func location(_ coordinate: Coordinate, accuracy: Distance = .meters(10), at date: Date) -> Location {
    Location(coordinate: coordinate, accuracy: accuracy, date: date)
}

/// The access a test's person gives: while in use.
let granted = LocationAuthorization(access: .granted(.whileInUse))
