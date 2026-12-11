import NamusKitCore
import NamusKitPlaces

/// What went wrong with something a location screen was asked to do, in terms the person can be told.
///
/// The kit's three models share one error, as they fail in the same ways: the person's permission, the device's
/// location, and the app's search or sender. They write the underlying error to their log; these cases say what to
/// tell the person.
public enum PlacesUIError: Error, Sendable, Hashable {
    /// The person doesn't let the app have their location: the access says how, so the screen can say what to change
    /// (Settings for the app, or Location Services for the whole device).
    case notAuthorized(LocationAuthorization.Access)
    /// No location good enough came in time, or the system stopped giving locations.
    case locationUnavailable
    /// The app's search for places failed.
    case searchFailed
    /// The app couldn't send a share's first update, so it didn't start.
    case sendFailed
    /// The person shares with that recipient already, and the stop policy doesn't replace a share.
    case alreadySharing
    /// The share isn't on: it hasn't started, or it has ended.
    case notSharing
    /// Nobody was chosen to share with.
    case noRecipients
    /// More recipients than the recipient policy allows were chosen.
    case tooManyRecipients(limit: Int)
    /// The duration isn't one the sheet offers, or extending by it adds no time, as when a share runs as long as the
    /// durations allow already.
    case durationNotOffered
    /// The person or the app stopped it, or its task was cancelled, before it was done.
    case cancelled
    /// Low Power Mode is on, and the stop policy stops shares while it is.
    case lowPowerMode

    /// The case that says what a NamusKitPlaces error means for the person.
    init(_ error: PlacesError) {
        switch error {
        case .notAuthorized(let access): self = .notAuthorized(access)
        case .locationUnavailable: self = .locationUnavailable
        case .sendFailed: self = .sendFailed
        case .alreadyStarted: self = .alreadySharing
        case .ended: self = .notSharing
        case .cancelled: self = .cancelled
        // The kit watches no geofences; a monitor's limit can't reach it.
        case .tooManyGeofences: self = .locationUnavailable
        }
    }

    /// Whether the screen turned the request down, a warning in the log, rather than failing at it, an error.
    var isRefusal: Bool {
        switch self {
        case .notAuthorized, .alreadySharing, .notSharing, .noRecipients, .tooManyRecipients, .durationNotOffered,
             .cancelled, .lowPowerMode:
            true
        case .locationUnavailable, .searchFailed, .sendFailed:
            false
        }
    }
}

extension PlacesUIError: LoggableError {
    /// The case, with the access for ``notAuthorized(_:)`` and the limit for ``tooManyRecipients(limit:)``.
    public var logDescription: String {
        switch self {
        case .notAuthorized(let access): "PlacesUIError.notAuthorized \(access.logName)"
        case .locationUnavailable: "PlacesUIError.locationUnavailable"
        case .searchFailed: "PlacesUIError.searchFailed"
        case .sendFailed: "PlacesUIError.sendFailed"
        case .alreadySharing: "PlacesUIError.alreadySharing"
        case .notSharing: "PlacesUIError.notSharing"
        case .noRecipients: "PlacesUIError.noRecipients"
        case .tooManyRecipients(let limit): "PlacesUIError.tooManyRecipients \(limit)"
        case .durationNotOffered: "PlacesUIError.durationNotOffered"
        case .cancelled: "PlacesUIError.cancelled"
        case .lowPowerMode: "PlacesUIError.lowPowerMode"
        }
    }
}

extension LocationAuthorization.Access {
    /// The access's name for logs, such as "denied" or "whileInUse": never anything about where the person is.
    var logName: String {
        switch self {
        case .notDetermined: "notDetermined"
        case .denied: "denied"
        case .restricted: "restricted"
        case .servicesOff: "servicesOff"
        case .granted(let scope): scope.rawValue
        }
    }
}
