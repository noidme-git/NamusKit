/// Where a Tor client is: off, starting, ready to carry traffic, or failed.
///
/// ```swift
/// for await state in client.stateUpdates() {
///     switch state {
///     case .off: showOff()
///     case .starting(let progress): showProgress(progress)
///     case .ready: showConnected()
///     case .failed(let error): showFailure(error)
///     }
/// }
/// ```
public enum TorState: Sendable, Hashable {
    /// Not running: never started, or stopped.
    case off
    /// Bootstrapping: building its view of the Tor network. `progress` runs from 0 to 1.
    case starting(progress: Double)
    /// Ready: `route` carries traffic through Tor.
    case ready(TorRoute)
    /// Can't carry traffic, for the reason given. A ``TorError/bootstrapTimedOut`` client may still become ready.
    case failed(TorError)

    /// The route to send traffic on, while the client is ready; nil otherwise.
    public var route: TorRoute? {
        if case .ready(let route) = self { route } else { nil }
    }

    /// Whether the client can carry traffic now.
    public var isReady: Bool {
        route != nil
    }

    /// The state's name, safe for a log: never the route's address.
    var name: String {
        switch self {
        case .off: "off"
        case .starting: "starting"
        case .ready: "ready"
        case .failed: "failed"
        }
    }
}
