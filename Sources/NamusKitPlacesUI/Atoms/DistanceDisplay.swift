import Foundation
import NamusKitPlaces

/// How far away something is, ready for NamusKitUI's `DistanceText`: a distance rounded honestly for the precision of
/// the locations it came from, and the floor under which the text says only "Less than".
///
/// A distance worked out from a coarse location knows only as much as the location: from a district's, nothing under
/// about 5 km. So the display never shows a figure finer than the precision. It rounds the distance with
/// NamusKitPlaces' `Distance.rounded(for:)`, and puts the floor at the precision's smallest step, and never under
/// 1 km, `DistanceText`'s own floor: a place 300 m away reads "Less than 1 km away" from an exact location, and one
/// 3 km away "Less than 5 km away" from a district's.
///
/// ```swift
/// let shown = DistanceDisplay(between: here.coordinate, and: place.coordinate, precision: .neighborhood)
/// DistanceText(shown.distance, floor: shown.floor)
/// ```
///
/// Work the distance out from the coarsened location (NamusKitPlaces' `Location.coarsened(to:)`), and pass the coarser
/// precision of the two ends: rounding hides a figure, and only coarsening hides a place.
public struct DistanceDisplay: Sendable, Hashable {
    /// The distance to show, rounded for the precision: zero when it's under the precision's smallest step, which
    /// `DistanceText` reads as less than ``floor``.
    public let distance: Measurement<UnitLength>
    /// The least distance shown as a figure: the precision's smallest step, and never under 1 km.
    public let floor: Measurement<UnitLength>

    /// The display of `distance`, known to `precision`.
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

    /// The display of the distance between two coordinates, known to `precision`.
    ///
    /// - Parameters:
    ///   - origin: One end, such as the person's coarsened location.
    ///   - destination: The other end, such as a place.
    ///   - precision: The coarser precision of the two ends.
    public init(between origin: Coordinate, and destination: Coordinate, precision: LocationPrecision) {
        self.init(origin.distance(to: destination), precision: precision)
    }

    /// Whether the distance is under the floor, so the text says only "Less than" the floor.
    public var isBelowFloor: Bool {
        distance < floor
    }

    /// The distance for a value with no floor of its own, such as NamusKitUI's `PlaceSummary` or `ProfileSummary`,
    /// whose views read anything under 1 km as "Less than 1 km": the distance when that's honest, and nil when it's
    /// under a floor above 1 km, where those views would claim more than the precision knows.
    public var summaryDistance: Measurement<UnitLength>? {
        isBelowFloor && floor > Self.textFloor.measurement ? nil : distance
    }

    /// The floor `DistanceText` keeps by default: 1 km.
    static let textFloor = Distance.kilometers(1)
}

extension LocationPrecision {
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
