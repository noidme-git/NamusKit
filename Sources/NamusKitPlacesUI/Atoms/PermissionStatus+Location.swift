import NamusKitPlaces
import NamusKitUI

// The one mapping of a location permission into the status a screen shows: the models show it as their `permission`,
// and NamusKitOnboardingUI's location source reads it, so one system state shows as one status. It's the package's,
// not an app's: an app reads a status from those models and sources.

extension PermissionStatus {
    /// The status a permission screen shows for what the person lets the app know about where they are.
    ///
    /// Access while in use or always is `authorized`, or `limited` when the person turned Precise Location off: the app
    /// gets only an approximate location. Location Services turned off for the whole device is `restricted`: the switch
    /// is under Privacy & Security, not on the app's own page in Settings, so there's no action a screen can offer that
    /// would turn it back on. A model's ``PlacesUIError/notAuthorized(_:)`` keeps the difference, for a screen that
    /// says which switch to turn.
    package init(_ authorization: LocationAuthorization) {
        self = switch authorization.access {
        case .notDetermined: .notDetermined
        case .denied: .denied
        case .restricted, .servicesOff: .restricted
        case .granted: authorization.accuracy == .reduced ? .limited : .authorized
        }
    }
}
