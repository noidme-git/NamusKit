import Foundation

/// Something a ``LocationSource`` reports while the app follows the device's location.
public enum LocationUpdate: Sendable, Hashable {
    /// Where the device is now, or, as the first update, where it was last: check the location's date.
    case location(Location)
    /// The person changed what they let the app know. While the permission doesn't allow updates, no location comes.
    case authorizationChanged(LocationAuthorization)
    /// The device can't tell where it is for now, such as underground; locations come again when it can.
    case unavailable
}
