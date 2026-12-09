/// What the person lets the app know about where they are: whether it may have their location at all, when, and how
/// precisely.
///
/// ```swift
/// switch await source.authorization.access {
/// case .notDetermined: showAskButton()
/// case .granted: startSharing()
/// case .denied, .restricted, .servicesOff: showHowToTurnItOn()
/// }
/// ```
public struct LocationAuthorization: Sendable, Hashable, Codable {
    /// Whether the app may have the person's location, and when.
    public var access: Access
    /// How precise the locations the app gets are.
    public var accuracy: Accuracy

    /// Creates an authorization.
    ///
    /// - Parameters:
    ///   - access: Whether the app may have the person's location, and when.
    ///   - accuracy: How precise the locations are; full by default.
    public init(access: Access, accuracy: Accuracy = .full) {
        self.access = access
        self.accuracy = accuracy
    }

    /// The authorization of an app that hasn't asked yet.
    public static let notDetermined = LocationAuthorization(access: .notDetermined)

    /// Whether the app gets locations now: when the person granted it access, while in use or always.
    public var allowsUpdates: Bool {
        if case .granted = access { true } else { false }
    }

    /// When the app may have the person's location.
    public enum Scope: String, Sendable, Hashable, CaseIterable, Codable {
        /// While the app is in use: on screen, or running in the background with the system's location indicator.
        case whileInUse
        /// At any time, including while the app is in the background or not running: what geofences need for their
        /// events to wake the app.
        case always
    }

    /// Whether the app may have the person's location.
    public enum Access: Sendable, Hashable, Codable {
        /// The app hasn't asked yet: asking shows the system's prompt.
        case notDetermined
        /// The person said no, or turned location off for the app in Settings.
        case denied
        /// The person can't allow it, such as under parental controls or a device management profile.
        case restricted
        /// Location Services are off for the whole device.
        case servicesOff
        /// The person lets the app have their location, while it's in use or always.
        case granted(Scope)
    }

    /// How precise the locations the app gets are.
    public enum Accuracy: String, Sendable, Hashable, CaseIterable, Codable {
        /// As precise as the device can measure.
        case full
        /// Approximate: the person turned Precise Location off, and the system gives a location a few kilometres
        /// across instead. Geofences don't work, and live sharing is as coarse as the system's location.
        case reduced
    }

    /// A short name for logs, such as "whileInUse" or "always, reduced": never anything about where the person is.
    var logName: String {
        let access = switch access {
        case .notDetermined: "notDetermined"
        case .denied: "denied"
        case .restricted: "restricted"
        case .servicesOff: "servicesOff"
        case .granted(let scope): scope.rawValue
        }
        return accuracy == .reduced ? "\(access), reduced" : access
    }

    /// Whether asking for `scope` can show the system's prompt now: when the app hasn't asked yet, or, once, to go from
    /// while in use to always.
    func canAsk(for scope: Scope, hasAskedForAlways: Bool) -> Bool {
        switch access {
        case .notDetermined: true
        case .granted(.whileInUse): scope == .always && !hasAskedForAlways
        case .granted(.always), .denied, .restricted, .servicesOff: false
        }
    }
}
