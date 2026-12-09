/// What a WebRTC engine makes a peer connection with: its ICE servers and how it gathers and checks candidates.
///
/// An ``ICEPolicy`` makes one for each call; an engine maps it onto its own configuration type.
public struct PeerConnectionConfiguration: Sendable, Hashable {
    /// Which candidates ICE may use.
    public enum TransportPolicy: Sendable, Hashable {
        /// Every kind: direct, through STUN, and relayed.
        case all
        /// Relay candidates only, which hides the device's address from the other side.
        case relayOnly
    }

    /// The STUN and TURN servers, in the order they're preferred.
    public var iceServers: [ICEServer]
    /// Which candidates ICE may use.
    public var transportPolicy: TransportPolicy
    /// How many candidates are gathered ahead of a local description: one or more gathers at once, as a call that may
    /// gather while it rings does; zero gathers only once a description is set.
    public var candidatePoolSize: Int
    /// Whether gathering goes on after it first completes, so a network that comes up during a call, such as mobile
    /// data after Wi-Fi, gets candidates too.
    public var gathersContinually: Bool
    /// Whether TCP candidates are gathered. Between two devices they practically never connect; a TURN server over
    /// TCP or TLS still works without them.
    public var gathersTCPCandidates: Bool
    /// The most networks IPv6 candidates are gathered on.
    public var maximumIPv6Networks: Int
    /// Whether link-local networks, which no other device beyond the link reaches, are left out.
    public var excludesLinkLocalNetworks: Bool
    /// How often pairs are checked while none works.
    public var checkIntervalWhileWeak: Duration
    /// How often the pairs a connection isn't using are checked, so they're ready when it moves.
    public var backupPairCheckInterval: Duration

    /// Creates a configuration.
    public init(
        iceServers: [ICEServer] = [],
        transportPolicy: TransportPolicy = .all,
        candidatePoolSize: Int = 0,
        gathersContinually: Bool = true,
        gathersTCPCandidates: Bool = false,
        maximumIPv6Networks: Int = 3,
        excludesLinkLocalNetworks: Bool = true,
        checkIntervalWhileWeak: Duration = .milliseconds(25),
        backupPairCheckInterval: Duration = .seconds(10)
    ) {
        self.iceServers = iceServers
        self.transportPolicy = transportPolicy
        self.candidatePoolSize = candidatePoolSize
        self.gathersContinually = gathersContinually
        self.gathersTCPCandidates = gathersTCPCandidates
        self.maximumIPv6Networks = maximumIPv6Networks
        self.excludesLinkLocalNetworks = excludesLinkLocalNetworks
        self.checkIntervalWhileWeak = checkIntervalWhileWeak
        self.backupPairCheckInterval = backupPairCheckInterval
    }
}
