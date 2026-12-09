import NamusKitCore

/// Why a Tor client can't carry the app's traffic.
///
/// A client reports these in ``TorState/failed(_:)``, and ``TorClient/proxy()`` throws them. None of them lets traffic
/// go another way: a ``TorRoute`` turns each into `APIError.routeUnavailable` and sends nothing.
public enum TorError: Error, Sendable, Hashable {
    /// The client is off: it was never started, or it was stopped.
    case notRunning
    /// The engine refused to start, with the code it returned. The code's meaning is the engine's own.
    case startFailed(code: Int32)
    /// The client wasn't ready within its ``BootstrapPolicy/timeout``. Under
    /// ``BootstrapPolicy/TimeoutAction/keepTrying`` the bootstrap goes on, and the client becomes ready if it finishes
    /// later.
    case bootstrapTimedOut
    /// The engine's run ended on its own, and the client restarted it as many times as its policy allows.
    case engineExited
    /// The task waiting for the proxy was cancelled.
    case cancelled
}

extension TorError: LoggableError {
    /// The case, and the engine's code for a failed start: nothing else.
    public var logDescription: String {
        switch self {
        case .notRunning: "TorError.notRunning"
        case .startFailed(let code): "TorError.startFailed \(code)"
        case .bootstrapTimedOut: "TorError.bootstrapTimedOut"
        case .engineExited: "TorError.engineExited"
        case .cancelled: "TorError.cancelled"
        }
    }
}
