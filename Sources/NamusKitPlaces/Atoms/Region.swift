import Foundation

/// A circle on the Earth: every point within ``radius`` of ``center``. A geofence watches one, and nearby searches
/// cover one with geohash cells.
///
/// ```swift
/// let home = Region(center: doorstep, radius: .meters(150))
/// home.contains(here)               // true or false, for a point
/// home.state(of: latestLocation)    // inside, outside or unknown, for a location that may be off
/// ```
public struct Region: Sendable, Hashable, Codable {
    /// The middle of the circle.
    public var center: Coordinate
    /// How far the circle reaches from its ``center``. Always finite and never negative: it's set only where it's
    /// checked.
    public private(set) var radius: Distance

    /// Creates a region.
    ///
    /// - Parameters:
    ///   - center: The middle of the circle.
    ///   - radius: How far the circle reaches from `center`.
    /// - Precondition: `radius` is finite and not negative.
    public init(center: Coordinate, radius: Distance) {
        precondition(Self.isRadius(radius), "A region's radius is finite and not negative.")
        self.center = center
        self.radius = radius
    }

    /// Decodes a region, checking its radius.
    ///
    /// - Throws: `DecodingError.dataCorrupted` when the centre is out of range or the radius is negative or not finite.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let center = try container.decode(Coordinate.self, forKey: .center)
        let radius = try container.decode(Distance.self, forKey: .radius)
        guard Self.isRadius(radius) else {
            throw DecodingError.dataCorruptedError(
                forKey: .radius,
                in: container,
                debugDescription: "A radius is a finite number of metres, not negative."
            )
        }
        self.init(center: center, radius: radius)
    }

    /// Whether `coordinate` is within the circle, its edge included.
    public func contains(_ coordinate: Coordinate) -> Bool {
        center.distance(to: coordinate) <= radius
    }

    /// Whether a device at `location` is inside the circle, taking its accuracy into account: ``RegionState/inside``
    /// when the whole circle of its accuracy is within the region, ``RegionState/outside`` when none of it is, and
    /// ``RegionState/unknown`` when the location is too rough to tell.
    public func state(of location: Location) -> RegionState {
        let distance = center.distance(to: location.coordinate)
        if distance + location.accuracy <= radius {
            return .inside
        }
        if distance - location.accuracy > radius {
            return .outside
        }
        return .unknown
    }

    static func isRadius(_ radius: Distance) -> Bool {
        radius.meters.isFinite && radius.meters >= 0
    }
}

/// Whether a device is inside a region.
public enum RegionState: String, Sendable, Hashable, CaseIterable, Codable {
    /// Not known yet, or not known now, such as before the system has a location or while it can't watch the region.
    case unknown
    /// The device is inside the region.
    case inside
    /// The device is outside the region.
    case outside
}
