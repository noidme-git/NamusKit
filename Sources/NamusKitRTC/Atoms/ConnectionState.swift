/// Where a peer connection stands: ICE and DTLS together, as WebRTC's connection state says.
public enum ConnectionState: Sendable, Hashable {
    /// Made, and not checking yet.
    case new
    /// Checking pairs, or setting up DTLS on one.
    case connecting
    /// Media can flow.
    case connected
    /// The pair in use stopped answering; it may come back by itself.
    case disconnected
    /// No pair works.
    case failed
    /// Closed.
    case closed
}

/// Where a peer connection's candidate gathering stands.
public enum GatheringState: Sendable, Hashable {
    /// Not gathering yet.
    case new
    /// Gathering.
    case gathering
    /// Done, until something starts it again.
    case complete
}

extension ConnectionState {
    /// The state's name, for logs.
    var logName: String {
        switch self {
        case .new: "new"
        case .connecting: "connecting"
        case .connected: "connected"
        case .disconnected: "disconnected"
        case .failed: "failed"
        case .closed: "closed"
        }
    }
}

extension GatheringState {
    /// The state's name, for logs.
    var logName: String {
        switch self {
        case .new: "new"
        case .gathering: "gathering"
        case .complete: "complete"
        }
    }
}
