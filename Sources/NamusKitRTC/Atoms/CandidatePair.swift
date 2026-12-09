/// The two candidates a connection's media goes between, by kind and family only: how direct the path is.
public struct CandidatePair: Sendable, Hashable {
    /// How a connection's media travels.
    public enum Path: Sendable, Hashable {
        /// Straight between the two devices' own addresses, or one found while checking.
        case direct
        /// Through a public address a STUN server told one side about.
        case serverReflexive
        /// Through a TURN server.
        case relay
    }

    /// How this device's end was found.
    public var local: ICECandidate.Kind
    /// How the other side's end was found.
    public var remote: ICECandidate.Kind
    /// The family of the addresses, or nil when both are hidden.
    public var addressFamily: ICECandidate.AddressFamily?

    /// Creates a pair.
    public init(local: ICECandidate.Kind, remote: ICECandidate.Kind, addressFamily: ICECandidate.AddressFamily?) {
        self.local = local
        self.remote = remote
        self.addressFamily = addressFamily
    }

    /// The path is only as direct as its least direct end: a relay at either end relays, a public address from STUN at
    /// either end goes through it, and anything else is direct.
    public var path: Path {
        let kinds = [local, remote]
        if kinds.contains(.relay) { return .relay }
        if kinds.contains(.serverReflexive) { return .serverReflexive }
        return .direct
    }
}

extension CandidatePair.Path {
    /// The path's name, for logs.
    var logName: String {
        switch self {
        case .direct: "direct"
        case .serverReflexive: "through STUN"
        case .relay: "relayed"
        }
    }
}
