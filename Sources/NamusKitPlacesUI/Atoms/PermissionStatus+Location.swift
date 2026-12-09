import NamusKitPlaces
import NamusKitUI

extension PermissionStatus {
    /// The status a permission screen shows for what the person lets the app know about where they are.
    ///
    /// Access while in use or always is ``authorized``, unless the person turned Precise Location off, which is
    /// ``limited``: the app gets only an approximate location. Location Services turned off for the whole device is
    /// ``denied``, as only the person can turn them on again, in Settings; a model's
    /// ``PlacesUIError/notAuthorized(_:)`` keeps the difference, for a screen that says which switch to turn.
    public init(_ authorization: LocationAuthorization) {
        switch authorization.access {
        case .notDetermined: self = .notDetermined
        case .denied, .servicesOff: self = .denied
        case .restricted: self = .restricted
        case .granted: self = authorization.accuracy == .reduced ? .limited : .authorized
        }
    }
}
