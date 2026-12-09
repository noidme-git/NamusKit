import NamusKitCore

/// What went wrong finding, sharing or watching a location.
public enum PlacesError: Error, Hashable, Sendable {
    /// The person hasn't let the app have their location: the access says how, so the app can say what to change.
    case notAuthorized(LocationAuthorization.Access)
    /// No location good enough came in time, or the system stopped giving locations.
    case locationUnavailable
    /// The app's sender couldn't send a share's first update, so the share didn't start.
    case sendFailed
    /// The share is starting or sharing already: a share starts once.
    case alreadyStarted
    /// The share has ended, and why: a share that ended doesn't start again, so make a new one.
    case ended(LocationShare.EndReason)
    /// The share was stopped, or the waiting task cancelled, before it started.
    case cancelled
    /// The monitor already watches as many geofences as it may: the system watches only a few for each app.
    case tooManyGeofences(limit: Int)
}

extension PlacesError: LoggableError {
    /// The case, the access for ``notAuthorized(_:)``, the reason for ``ended(_:)`` and the limit for
    /// ``tooManyGeofences(limit:)``.
    public var logDescription: String {
        switch self {
        case .notAuthorized(let access):
            "PlacesError.notAuthorized \(LocationAuthorization(access: access).logName)"
        case .locationUnavailable: "PlacesError.locationUnavailable"
        case .sendFailed: "PlacesError.sendFailed"
        case .alreadyStarted: "PlacesError.alreadyStarted"
        case .ended(let reason): "PlacesError.ended \(reason.rawValue)"
        case .cancelled: "PlacesError.cancelled"
        case .tooManyGeofences(let limit): "PlacesError.tooManyGeofences \(limit)"
        }
    }
}
