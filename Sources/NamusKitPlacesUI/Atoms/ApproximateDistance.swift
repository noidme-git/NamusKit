import Foundation
import NamusKitPlaces

/// How far away something is, as far as the locations it came from know, ready for NamusKitUI's `DistanceText`: a
/// distance rounded for their precision, and the floor under which the text says only "Less than".
///
/// A distance worked out from a coarse location knows only as much as the location: from a district's, nothing under
/// about 5 km. So it never holds a figure finer than the precision. It rounds the distance with NamusKitPlaces'
/// `Distance.rounded(for:)`, and puts the floor at the precision's smallest step, and never under 1 km,
/// `DistanceText`'s own floor: a place 300 m away reads "Less than 1 km away" from an exact location, and one 3 km away
/// "Less than 5 km away" from a district's.
///
/// ```swift
/// let distance = ApproximateDistance(from: here, to: place.coordinate, precision: .neighborhood)
/// DistanceText(distance.distance, floor: distance.floor)
/// ```
///
/// Work the distance out from the coarsened location (NamusKitPlaces' `Location.coarsened(to:)`), and pass the coarser
/// precision of the two ends: rounding hides a figure, and only coarsening hides a place.
public struct ApproximateDistance: Sendable, Hashable {
    /// The distance, rounded for the precision: zero when it's under the precision's smallest step, which
    /// `DistanceText` reads as less than ``floor``.
    public let distance: Measurement<UnitLength>
    /// The least distance shown as a figure: the precision's smallest step, and never under 1 km.
    public let floor: Measurement<UnitLength>

    /// The approximate distance `distance`, known to `precision`.
    ///
    /// - Parameters:
    ///   - distance: How far apart the two ends are.
    ///   - precision: The coarser precision of the two locations the distance came from.
    public init(_ distance: Distance, precision: LocationPrecision) {
        let floorDistance = max(precision.smallestShownDistance, Self.textFloor)
        floor = floorDistance.measurement
        switch distance.rounded(for: precision) {
        case .lessThan:
            self.distance = Distance.zero.measurement
        case .about(let rounded):
            self.distance = rounded.measurement
        }
    }

    /// The approximate distance between two coordinates, known to `precision`.
    ///
    /// - Parameters:
    ///   - origin: One end, such as the person's coarsened location.
    ///   - destination: The other end, such as a place.
    ///   - precision: The coarser precision of the two ends.
    public init(between origin: Coordinate, and destination: Coordinate, precision: LocationPrecision) {
        self.init(origin.distance(to: destination), precision: precision)
    }

    /// The approximate distance from a measured location to a coordinate, known to the coarser of `precision` and the
    /// precision the location's accuracy supports.
    ///
    /// A location measured roughly, as when the person turned Precise Location off, can be kilometres out, so a
    /// distance from it is rounded as coarsely as its accuracy, whatever precision it was asked for: 100 m or better
    /// supports an exact distance, 1 km or better a neighbourhood's, and anything wider only a district's.
    ///
    /// - Parameters:
    ///   - origin: Where the person is, as measured and coarsened.
    ///   - destination: The other end, such as a place.
    ///   - precision: The precision the location was asked for.
    public init(from origin: Location, to destination: Coordinate, precision: LocationPrecision) {
        let supported = LocationPrecision(supportedBy: origin.accuracy)
        let coarser = supported.isCoarser(than: precision) ? supported : precision
        self.init(between: origin.coordinate, and: destination, precision: coarser)
    }

    /// Whether the distance is under the floor, so the text says only "Less than" the floor.
    public var isBelowFloor: Bool {
        distance < floor
    }

    // Follow-up: the floor belongs in NamusKitUI's summary values, which own how a distance shows; `DistanceText`
    // already takes one. Once `PlaceSummary` carries a floor, the summary is given `floor` and this goes. Internal
    // until then, so removing it breaks no app.

    /// The distance for a value with no floor of its own, such as NamusKitUI's `PlaceSummary`, whose views read
    /// anything under 1 km as "Less than 1 km": the distance when that's honest, and nil when it's under a floor above
    /// 1 km, where those views would claim more than the precision knows.
    var summaryDistance: Measurement<UnitLength>? {
        isBelowFloor && floor > Self.textFloor.measurement ? nil : distance
    }

    /// The floor `DistanceText` keeps by default: 1 km.
    static let textFloor = Distance.kilometers(1)
}

extension LocationPrecision {
    /// The finest precision a location measured to `accuracy` supports: exact within 100 m, a neighbourhood's within
    /// 1 km, and a district's beyond, the accuracies NamusKitPlaces' `Locator` asks of each. A coarsened location's
    /// accuracy covers its cell, so it supports its own precision and no finer.
    init(supportedBy accuracy: Distance) {
        switch accuracy.meters {
        case ...100: self = .exact
        case ...1_000: self = .neighborhood
        default: self = .district
        }
    }

    /// The smallest distance shown as a figure at this precision: what a distance of zero rounds to as its bound, so
    /// it follows NamusKitPlaces' rounding wherever that goes.
    var smallestShownDistance: Distance {
        Distance.zero.rounded(for: self).distance
    }

    /// Whether this precision tells less than `other`: a district's is coarser than a neighbourhood's, and both are
    /// coarser than exact.
    func isCoarser(than other: LocationPrecision) -> Bool {
        (geohashLength ?? .max) < (other.geohashLength ?? .max)
    }
}
