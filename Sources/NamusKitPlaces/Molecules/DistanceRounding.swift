import Foundation

/// A distance rounded for showing someone how far away a person or place is, so it never says more than the locations
/// it was worked out from know.
///
/// ```swift
/// let shown = mine.coordinate.distance(to: theirs.coordinate).rounded(for: .neighborhood)
/// switch shown {
/// case .lessThan(let bound): "Less than \(bound.measurement.formatted())"
/// case .about(let distance): "About \(distance.measurement.formatted())"
/// }
/// ```
public enum RoundedDistance: Sendable, Hashable {
    /// Closer than this: too close to say how close at the precision asked for.
    case lessThan(Distance)
    /// About this far, rounded to a step that hides the exact distance.
    case about(Distance)

    /// The distance to show: the bound for ``lessThan(_:)``, the rounded distance for ``about(_:)``.
    public var distance: Distance {
        switch self {
        case .lessThan(let distance), .about(let distance): distance
        }
    }
}

extension Distance {
    /// The distance rounded for showing at `precision`: never finer than the precision, so a coarse location is
    /// never shown as an exact distance.
    ///
    /// A distance shorter than the precision's smallest step, 10 m when exact, 1 km for a neighbourhood and 5 km for
    /// a district, is shown as less than that step. A longer one is rounded to the nearest step, which grows with the
    /// distance: 10 m below 1 km, 100 m below 10 km, 1 km below 100 km and 10 km beyond, and is never smaller than
    /// the precision's own.
    ///
    /// Pass the coarser precision of the two locations the distance came from, and work the distance out from their
    /// coarsened locations (``Location/coarsened(to:)``): rounding alone doesn't stop someone who measures from several
    /// places from finding where a person is, but snapping their location to a cell does.
    public func rounded(for precision: LocationPrecision) -> RoundedDistance {
        let smallestStep = Self.smallestStep(for: precision)
        guard !meters.isNaN, meters >= smallestStep.meters else { return .lessThan(smallestStep) }
        let step = max(smallestStep.meters, Self.step(forMeters: meters))
        return .about(.meters((meters / step).rounded() * step))
    }

    /// The finest step a distance at `precision` is shown in.
    static func smallestStep(for precision: LocationPrecision) -> Distance {
        switch precision {
        case .exact: .meters(10)
        case .neighborhood: .kilometers(1)
        case .district: .kilometers(5)
        }
    }

    /// The step a distance of `meters` is rounded to, so the figure shown has one or two significant digits.
    static func step(forMeters meters: Double) -> Double {
        switch meters {
        case ..<1_000: 10
        case ..<10_000: 100
        case ..<100_000: 1_000
        default: 10_000
        }
    }
}
