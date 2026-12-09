/// A system permission an onboarding flow can ask for, each connected to the kit whose features need it.
///
/// - ``notifications``: showing the app's notifications, through NamusKitNotifications' `Notifier`
///   (``NotificationPermission``).
/// - ``contacts``: reading the people in the device's address book, through Apple's Contacts framework
///   (``SystemContactsPermission``).
/// - ``location``: knowing where the device is, through NamusKitPlaces' `Locator` (``LocationPermission``).
public enum Permission: String, Sendable, Hashable, CaseIterable, Codable {
    /// Showing the app's notifications: banners, sounds and the number on its icon.
    case notifications
    /// Reading the people in the device's address book.
    case contacts
    /// Knowing where the device is.
    case location
}
