import Foundation

/// A point on the Earth: a latitude and a longitude in degrees, on the WGS 84 datum that GPS and Core Location use.
///
/// A coordinate is always valid: latitude from -90 to 90, longitude from -180 to 180, both finite. Making one from
/// numbers that aren't gives nil, and decoding one throws, so values read from a network or a file are checked once,
/// where they come in.
///
/// ```swift
/// guard let station = Coordinate(latitude: 51.5308, longitude: -0.1238) else { return }
/// let walk = here.distance(to: station)
/// ```
///
/// A coordinate isn't `CustomStringConvertible`, so a log message can't interpolate it with `public:` by accident:
/// where someone is never goes into a log.
public struct Coordinate: Sendable, Hashable, Codable {
    /// Degrees north of the equator, from -90 (the South Pole) to 90 (the North Pole).
    public let latitude: Double
    /// Degrees east of the prime meridian, from -180 to 180.
    public let longitude: Double

    /// Creates a coordinate, or nil when either number is out of range or not finite.
    ///
    /// - Parameters:
    ///   - latitude: Degrees north of the equator, from -90 to 90.
    ///   - longitude: Degrees east of the prime meridian, from -180 to 180.
    public init?(latitude: Double, longitude: Double) {
        guard latitude.isFinite, longitude.isFinite,
              (-90...90).contains(latitude), (-180...180).contains(longitude) else { return nil }
        self.latitude = latitude
        self.longitude = longitude
    }

    /// A coordinate from numbers already known to be in range, such as a geohash cell's centre.
    init(checkedLatitude latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    /// Decodes a coordinate, checking its range.
    ///
    /// - Throws: `DecodingError.dataCorrupted` when either number is out of range or not finite.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let latitude = try container.decode(Double.self, forKey: .latitude)
        let longitude = try container.decode(Double.self, forKey: .longitude)
        guard let coordinate = Coordinate(latitude: latitude, longitude: longitude) else {
            throw DecodingError.dataCorrupted(DecodingError.Context(
                codingPath: decoder.codingPath,
                debugDescription: "A latitude from -90 to 90 and a longitude from -180 to 180 were expected."
            ))
        }
        self = coordinate
    }

    /// The distance to `other` along the Earth's surface.
    ///
    /// It's the great-circle distance on a sphere of the Earth's mean radius, within about half a percent of the
    /// distance on the WGS 84 ellipsoid: plenty for "how far" and "is it inside", though not for surveying.
    public func distance(to other: Coordinate) -> Distance {
        let latitude1 = latitude * .pi / 180
        let latitude2 = other.latitude * .pi / 180
        let deltaLatitude = latitude2 - latitude1
        let deltaLongitude = (other.longitude - longitude) * .pi / 180
        let halfChord = sin(deltaLatitude / 2) * sin(deltaLatitude / 2)
            + cos(latitude1) * cos(latitude2) * sin(deltaLongitude / 2) * sin(deltaLongitude / 2)
        let angle = 2 * atan2(halfChord.squareRoot(), max(0, 1 - halfChord).squareRoot())
        return .meters(Earth.meanRadius * angle)
    }
}

/// The figures of the Earth the kit's maths uses.
enum Earth {
    /// The mean radius in metres (IUGG): the sphere the distances are measured on.
    static let meanRadius = 6_371_008.8
    /// The length of one degree of latitude, or of longitude at the equator, on that sphere: about 111 km.
    static let metersPerDegree = meanRadius * .pi / 180
}
