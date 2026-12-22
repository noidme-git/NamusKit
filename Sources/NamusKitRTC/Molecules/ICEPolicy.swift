/// How a call finds its path: which servers ICE asks, the order this device's candidates are signalled in, and what a
/// ringing call may do.
///
/// ICE asks every server in ``serversInUse`` at once: the list's order is only the order the engine is handed them in,
/// not a fallback. A second STUN server is a spare that answers alongside the first, at the cost of one more request
/// for each network. TURN is off by default (``usesTURN``): a relay carries the media through a server, so an app turns
/// it on only once it knows direct paths fail for its people.
///
/// The session signals this device's candidates in the order that reveals least first: its own addresses, IPv6 before
/// IPv4, as IPv6 needs no server to reach a device directly; then public addresses from STUN; relays last. That order
/// is only the order they're sent in: ICE checks pairs by each candidate's priority, whatever order they arrive in.
///
/// ```swift
/// let policy = ICEPolicy(servers: [
///     ICEServer(urls: ["stun:stun.example.com:3478"])!,
///     ICEServer(urls: ["stun:stun.example.net:3478"])!,     // asked alongside the first
///     ICEServer(urls: ["turn:turn.example.com:3478"], username: user, credential: password)!,
/// ])
/// let configuration = policy.configuration(gathersAhead: false)
/// ```
public struct ICEPolicy: Sendable, Hashable {
    /// Whether a call that rings here may gather candidates before it's accepted.
    public enum GatheringWhileRinging: Sendable, Hashable {
        /// A contact's call gathers while it rings, so it connects the moment it's accepted; a stranger's waits.
        case contactsOnly
        /// No call gathers before it's accepted.
        case never
    }

    /// The STUN and TURN servers configured, whether or not ``usesSTUN`` and ``usesTURN`` let a connection ask them.
    public var servers: [ICEServer]
    /// Whether STUN servers are asked for this device's public address.
    public var usesSTUN: Bool
    /// Whether TURN servers may relay the media. Off by default.
    public var usesTURN: Bool
    /// Which candidates ICE may use: every kind by default, or relays only, which hides the device's address from the
    /// other side. Relays only needs ``usesTURN`` and a TURN server, or no path is found.
    public var transportPolicy: PeerConnectionConfiguration.TransportPolicy
    /// Whether a ringing call may gather candidates before it's accepted.
    public var gatheringWhileRinging: GatheringWhileRinging
    /// Whether an offer or answer waits a moment, a second or two at most, to carry the candidates gathered so far, so
    /// signalling that carries one message each way is enough. Candidates gathered later go on their own either way.
    public var bundlesCandidates: Bool
    /// The most networks IPv6 candidates are gathered on: enough for Wi-Fi, mobile data and a wired or VPN network,
    /// each one more set of pairs to check.
    public var maximumIPv6Networks: Int

    /// Creates a policy.
    ///
    /// - Parameters:
    ///   - servers: The STUN and TURN servers; a connection asks all of those in use at once.
    ///   - usesSTUN: Whether STUN servers are asked; on by default.
    ///   - usesTURN: Whether TURN servers may relay the media; off by default.
    ///   - transportPolicy: Which candidates ICE may use; every kind by default.
    ///   - gatheringWhileRinging: Whether a ringing call may gather before it's accepted; only a contact's by default.
    ///   - bundlesCandidates: Whether an offer or answer waits briefly to carry its candidates; on by default.
    ///   - maximumIPv6Networks: The most networks IPv6 candidates are gathered on; three by default.
    public init(
        servers: [ICEServer] = [],
        usesSTUN: Bool = true,
        usesTURN: Bool = false,
        transportPolicy: PeerConnectionConfiguration.TransportPolicy = .all,
        gatheringWhileRinging: GatheringWhileRinging = .contactsOnly,
        bundlesCandidates: Bool = true,
        maximumIPv6Networks: Int = 3
    ) {
        self.servers = servers
        self.usesSTUN = usesSTUN
        self.usesTURN = usesTURN
        self.transportPolicy = transportPolicy
        self.gatheringWhileRinging = gatheringWhileRinging
        self.bundlesCandidates = bundlesCandidates
        self.maximumIPv6Networks = maximumIPv6Networks
    }

    /// The devices' own addresses only: no server hears of the connection.
    public static let direct = ICEPolicy(usesSTUN: false)

    /// The servers a connection asks, all at once: the STUN ones while ``usesSTUN`` is on, then the TURN ones while
    /// ``usesTURN`` is on, each in the order ``servers`` lists them.
    public var serversInUse: [ICEServer] {
        let stun = usesSTUN ? servers.filter { $0.kind == .stun } : []
        let turn = usesTURN ? servers.filter { $0.kind == .turn } : []
        return stun + turn
    }

    /// The configuration of a connection under this policy: the policy's choices, and the kit's own for the rest.
    ///
    /// - Parameter gathersAhead: Whether it gathers before a description is set, as a call that rings here may.
    public func configuration(gathersAhead: Bool) -> PeerConnectionConfiguration {
        PeerConnectionConfiguration(
            iceServers: serversInUse,
            transportPolicy: transportPolicy,
            candidatePoolSize: gathersAhead ? 1 : 0,
            maximumIPv6Networks: maximumIPv6Networks
        )
    }

    /// Whether a call from `peer` may gather candidates while it rings, before it's accepted.
    public func mayGatherWhileRinging(for peer: PeerTrust) -> Bool {
        gatheringWhileRinging == .contactsOnly && peer == .contact
    }

    /// `candidates` in the order they're signalled: the devices' own addresses first, IPv6 before IPv4 and hidden ones
    /// after both; then those found while checking; then public addresses from STUN, IPv6 first; relays last. UDP
    /// goes before TCP, and candidates otherwise alike keep their order. ICE pairs them by priority, not by this order.
    func ordered(_ candidates: [ICECandidate]) -> [ICECandidate] {
        candidates.enumerated()
            .sorted { lhs, rhs in
                let left = Self.rank(of: lhs.element)
                let right = Self.rank(of: rhs.element)
                return left != right ? left < right : lhs.offset < rhs.offset
            }
            .map(\.element)
    }

    /// Where a candidate goes in ``ordered(_:)``: lower first.
    static func rank(of candidate: ICECandidate) -> Int {
        let family = switch candidate.addressFamily {
        case .ipv6: 0
        case .ipv4: 1
        case nil: 2
        }
        let kind = switch candidate.kind {
        case .host: 0
        case .peerReflexive: 1
        case .serverReflexive: 2
        case .relay: 3
        }
        return kind * 10 + family * 2 + (candidate.transport == .udp ? 0 : 1)
    }
}
