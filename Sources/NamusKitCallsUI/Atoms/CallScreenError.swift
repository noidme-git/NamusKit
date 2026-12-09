import NamusKitCore

/// Why a ``CallScreenModel`` turned down something the person asked before it reached the `CallCenter` or the app's
/// ``CallMediaService``.
///
/// What those throw, such as NamusKitCalls' `CallError.busy` for a call started during another, reaches
/// ``CallScreenFailure`` as it is; this is the model's own reason.
public enum CallScreenError: Error, Sendable, Hashable {
    /// The control isn't offered now, by the model's ``CallControlPolicy``: adding someone to a call that's full or
    /// not through yet, the camera in an app without video or during a call on hold, the speaker off with nowhere
    /// else for the sound to go.
    case notAllowed(CallControl)
    /// The sound can't go to the route asked for: it isn't among the ``CallScreenModel/availableAudioRoutes``, as when
    /// the headphones were unplugged a moment before.
    case routeUnavailable(AudioRoute)
}

extension CallScreenError: LoggableError {
    /// The case and the control or route it's about.
    public var logDescription: String {
        switch self {
        case .notAllowed(let control): "CallScreenError.notAllowed \(control.logName)"
        case .routeUnavailable(let route): "CallScreenError.routeUnavailable \(route.logName)"
        }
    }
}
