/// Whether the person lets the app show notifications.
///
/// The system asks the person only once. After that, asking again returns what they chose, and only the Settings app
/// changes it.
public enum NotificationAuthorization: Sendable, Hashable, CaseIterable {
    /// The app hasn't asked yet.
    case notDetermined
    /// The person said no, or turned notifications off in Settings.
    case denied
    /// The person said yes. An App Clip's permission for a limited time counts as this too.
    case authorized
    /// The app may deliver notifications quietly, to the notification list only, without having asked. The person
    /// decides to keep them or turn them off from the first one they see.
    case provisional

    /// Whether the system delivers the app's notifications: when ``authorized`` or ``provisional``.
    public var allowsDelivery: Bool {
        switch self {
        case .authorized, .provisional: true
        case .notDetermined, .denied: false
        }
    }

    /// What the app asks permission for.
    public struct Options: OptionSet, Sendable, Hashable {
        /// The options as bits.
        public let rawValue: Int

        /// Creates options from their bits.
        public init(rawValue: Int) {
            self.rawValue = rawValue
        }

        /// Showing banners and alerts.
        public static let alert = Options(rawValue: 1 << 0)
        /// Playing sounds.
        public static let sound = Options(rawValue: 1 << 1)
        /// Showing a number on the app's icon.
        public static let badge = Options(rawValue: 1 << 2)
        /// Delivering quietly without asking first: the request succeeds at once as ``provisional``, and the person
        /// decides from the first notification they see.
        public static let provisional = Options(rawValue: 1 << 3)
        /// Critical alerts, which sound even when the device is muted. The app needs Apple's critical alerts
        /// entitlement.
        public static let criticalAlert = Options(rawValue: 1 << 4)
        /// A link to the app's own notification settings in the system's notification settings, which reaches the app
        /// as a ``NotificationEvent/settingsRequested(_:)`` event.
        public static let providesAppSettings = Options(rawValue: 1 << 5)

        /// Alerts, sounds and badges: what most apps ask for.
        public static let standard: Options = [.alert, .sound, .badge]
    }
}
