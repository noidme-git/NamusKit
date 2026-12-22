import Contacts
import NamusKitNotifications
import NamusKitUI

// Each framework reports its permission in a type of its own. These map them into NamusKitUI's `PermissionStatus`,
// the one value a permission screen shows, so a screen never needs to know which framework a permission came from.
// They're internal: an app reads a status from a `PermissionSource`, and keeping them out of the public surface means
// another kit can map the same types without an app meeting two initialisers with one signature. A location
// permission is NamusKitPlacesUI's to map, as its screens show it too.

extension PermissionStatus {
    /// The status of the app's notifications: `provisional`, which delivers quietly to the notification list, is
    /// ``PermissionStatus/limited``, and the other cases map to those of the same names.
    init(_ authorization: NotificationAuthorization) {
        self = switch authorization {
        case .notDetermined: .notDetermined
        case .denied: .denied
        case .authorized: .authorized
        case .provisional: .limited
        }
    }

    /// The status of the app's access to the device's address book: access to only the people the person chose is
    /// ``PermissionStatus/limited``, and the other cases map to those of the same names.
    init(_ status: CNAuthorizationStatus) {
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
