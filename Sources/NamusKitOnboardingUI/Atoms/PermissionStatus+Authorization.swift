import Contacts
import NamusKitNotifications
import NamusKitPlaces
import NamusKitUI

// Each framework reports its permission in a type of its own. These map them into NamusKitUI's `PermissionStatus`,
// the one value a permission screen shows, so a screen never needs to know which framework a permission came from.

extension PermissionStatus {
    /// The status of the app's notifications: `provisional`, which delivers quietly to the notification list, is
    /// ``PermissionStatus/limited``, and the other cases map to those of the same names.
    public init(_ authorization: NotificationAuthorization) {
        self = switch authorization {
        case .notDetermined: .notDetermined
        case .denied: .denied
        case .authorized: .authorized
        case .provisional: .limited
        }
    }

    /// The status of the app's access to the device's location.
    ///
    /// Access while in use or always is ``PermissionStatus/authorized``, or ``PermissionStatus/limited`` when the
    /// person turned Precise Location off. Location Services turned off for the whole device is
    /// ``PermissionStatus/denied``: like a refusal, the person turns it back on in Settings.
    public init(_ authorization: LocationAuthorization) {
        self = switch authorization.access {
        case .notDetermined: .notDetermined
        case .denied, .servicesOff: .denied
        case .restricted: .restricted
        case .granted: authorization.accuracy == .reduced ? .limited : .authorized
        }
    }

    /// The status of the app's access to the device's address book: access to only the people the person chose is
    /// ``PermissionStatus/limited``, and the other cases map to those of the same names.
    public init(_ status: CNAuthorizationStatus) {
        self = switch status {
        case .notDetermined: .notDetermined
        case .restricted: .restricted
        case .denied: .denied
        case .authorized: .authorized
        case .limited: .limited
        @unknown default: .denied
        }
    }
}
