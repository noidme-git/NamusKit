import CoreLocation
import Foundation

// How Core Location's values map to the kit's: the authorization, a location, a monitor's event and record, and the
// flags the system sets on its updates and events.

/// The permission as Core Location reports it.
struct SystemAuthorization: Sendable, Equatable {
    /// Whether, and when, the app may have the location.
    var status: CLAuthorizationStatus
    /// Whether Precise Location is on for the app.
    var accuracy: CLAccuracyAuthorization
}

extension LocationAuthorization {
    /// The permission Core Location's `authorization` stands for.
    init(_ authorization: SystemAuthorization, servicesEnabled: Bool) {
        let access: LocationAuthorization.Access = switch authorization.status {
        case .notDetermined: .notDetermined
        case .restricted: .restricted
        case .denied: servicesEnabled ? .denied : .servicesOff
        case .authorizedWhenInUse: .granted(.whileInUse)
        case .authorizedAlways: .granted(.always)
        @unknown default: .denied
        }
        let accuracy: LocationAuthorization.Accuracy = authorization.accuracy == .reducedAccuracy ? .reduced : .full
        self.init(access: access, accuracy: accuracy)
    }
}

extension Location {
    /// A location from Core Location's, or nil for one that isn't valid: a negative accuracy, which is how Core
    /// Location marks an invalid location, one that isn't finite or is wider than the Earth, or a coordinate out of
    /// range.
    init?(systemLocation location: CLLocation) {
        guard Location.isAccuracy(.meters(location.horizontalAccuracy)),
              let coordinate = Coordinate(
                  latitude: location.coordinate.latitude,
                  longitude: location.coordinate.longitude
              ) else { return nil }
        self.init(coordinate: coordinate, accuracy: .meters(location.horizontalAccuracy), date: location.timestamp)
    }
}

extension RegionState {
    /// The side a Core Location monitor's state stands for: a circle's condition is satisfied inside it.
    init(_ state: CLMonitor.Event.State) {
        self = switch state {
        case .satisfied: .inside
        case .unsatisfied: .outside
        default: .unknown
        }
    }
}

extension RegionUpdate {
    /// What a Core Location monitor's event says.
    init(_ event: CLMonitor.Event) {
        self.init(identifier: event.identifier, state: RegionState(event.state), date: event.date)
    }
}

extension Region {
    /// The region a Core Location circle stands for, or nil when its numbers are out of range.
    init?(_ condition: CLMonitor.CircularGeographicCondition) {
        let radius = Distance.meters(condition.radius)
        guard Region.isRadius(radius),
              let center = Coordinate(latitude: condition.center.latitude, longitude: condition.center.longitude)
        else { return nil }
        self.init(center: center, radius: radius)
    }
}

extension MonitoredRegion {
    /// A region as a Core Location monitor keeps it, or nil when it isn't a circle the kit can stand for.
    init?(_ record: CLMonitor.Record) {
        guard let circle = record.condition as? CLMonitor.CircularGeographicCondition,
              let region = Region(circle) else { return nil }
        let state = RegionState(record.lastEvent.state)
        self.init(region: region, state: state, date: state == .unknown ? nil : record.lastEvent.date)
    }
}

extension SystemDiagnostics {
    /// The flags a live location update carries.
    init(_ update: CLLocationUpdate) {
        self.init(flags: [
            (update.authorizationDenied, .authorizationDenied),
            (update.authorizationDeniedGlobally, .authorizationDeniedGlobally),
            (update.authorizationRestricted, .authorizationRestricted),
            (update.authorizationRequestInProgress, .authorizationRequestInProgress),
            (update.insufficientlyInUse, .insufficientlyInUse),
            (update.serviceSessionRequired, .serviceSessionRequired),
            (update.accuracyLimited, .accuracyLimited),
            (update.locationUnavailable, .locationUnavailable),
            (update.stationary, .stationary)
        ])
    }

    /// The flags a monitor's event carries.
    init(_ event: CLMonitor.Event) {
        self.init(flags: [
            (event.authorizationDenied, .authorizationDenied),
            (event.authorizationDeniedGlobally, .authorizationDeniedGlobally),
            (event.authorizationRestricted, .authorizationRestricted),
            (event.authorizationRequestInProgress, .authorizationRequestInProgress),
            (event.insufficientlyInUse, .insufficientlyInUse),
            (event.serviceSessionRequired, .serviceSessionRequired),
            (event.accuracyLimited, .accuracyLimited),
            (event.conditionLimitExceeded, .conditionLimitExceeded),
            (event.conditionUnsupported, .conditionUnsupported),
            (event.persistenceUnavailable, .persistenceUnavailable)
        ])
    }

    /// The flags whose Boolean is true.
    private init(flags: [(isSet: Bool, flag: SystemDiagnostics)]) {
        self = flags.reduce(into: []) { diagnostics, pair in
            if pair.isSet {
                diagnostics.insert(pair.flag)
            }
        }
    }
}
