import Foundation
import NamusKitCore

/// The search for one location good enough at a precision, among the updates a source reports.
///
/// The first location that's recent and accurate enough ends the search. A recent one that's too rough is kept, the
/// best so far, for when time runs out. It decides only; the ``Locator`` keeps the time and logs.
struct LocationSearch: Sendable {
    /// How precise the location is wanted.
    let precision: LocationPrecision
    /// The oldest a location may be to count.
    let maximumAge: Duration
    /// The most accurate recent location so far that wasn't accurate enough.
    private(set) var best: Location?

    /// What an update did.
    enum Step: Equatable {
        /// A location good enough: the search is over.
        case found(Location)
        /// A recent location too rough for the precision, kept if it's the best so far.
        case rough(isBest: Bool)
        /// A location older than the maximum age, left out.
        case stale
        /// The device can't tell where it is for now.
        case unavailable
        /// The person changed the permission.
        case authorizationChanged(LocationAuthorization)
    }

    init(precision: LocationPrecision, maximumAge: Duration) {
        self.precision = precision
        self.maximumAge = maximumAge
    }

    /// Takes `update`, reported when the date is `now`.
    mutating func receive(_ update: LocationUpdate, now: Date) -> Step {
        switch update {
        case .location(let location):
            guard now.timeIntervalSince(location.date) <= maximumAge.timeInterval else { return .stale }
            if location.accuracy <= precision.sufficientAccuracy {
                return .found(location)
            }
            let isBest = best.map { location.accuracy < $0.accuracy } ?? true
            if isBest {
                best = location
            }
            return .rough(isBest: isBest)
        case .unavailable:
            return .unavailable
        case .authorizationChanged(let authorization):
            return .authorizationChanged(authorization)
        }
    }
}
