import NamusKitCore

/// Why a ``CallScreenModel`` turned down something the person asked before it reached the `CallCenter` or the app's
/// ``CallMediaControls``.
///
/// What those throw, such as NamusKitCalls' `CallError.busy` for a call started during another, reaches
/// ``CallScreenFailure`` as it is; this is the model's own reason.
public enum CallScreenError: Error, Sendable, Hashable {
    /// The control isn't offered now, by the model's ``CallControlPolicy``: adding someone to a call that's full or
    /// not through yet, the camera in an app without video or during a call on hold, a route that isn't there.
    case notAllowed(CallControl)
}

extension CallScreenError: LoggableError {
    /// The case and the control it's about.
    public var logDescription: String {
        switch self {
        case .notAllowed(let control): "CallScreenError.notAllowed \(control.logName)"
        }
    }
}
