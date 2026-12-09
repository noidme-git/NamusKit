import CoreLocation
import Foundation

// How Core Location's values map to the kit's: the permission, a location and a monitor's event.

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
    /// A location from Core Location's, or nil for one Core Location marks invalid.
    init?(systemLocation location: CLLocation) {
        guard location.horizontalAccuracy >= 0,
              let coordinate = Coordinate(
                  latitude: location.coordinate.latitude,
                  longitude: location.coordinate.longitude
              ) else { return nil }
        self.init(coordinate: coordinate, accuracy: .meters(location.horizontalAccuracy), date: location.timestamp)
    }
}

extension RegionUpdate {
    /// What a Core Location monitor's event says.
    init(_ event: CLMonitor.Event) {
        let state: RegionState = switch event.state {
        case .satisfied: .inside
        case .unsatisfied: .outside
        default: .unknown
        }
        self.init(identifier: event.identifier, state: state, date: event.date)
    }
}
