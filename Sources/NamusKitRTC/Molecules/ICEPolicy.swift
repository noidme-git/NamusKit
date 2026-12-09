/// How a call finds its path: which servers ICE asks, in which order candidates go, and what a ringing call may do.
///
/// The order it keeps is the one that costs least and reveals least: the devices' own addresses first, IPv6 before
/// IPv4, as IPv6 needs no server to reach a device directly; then public addresses from STUN, from the first STUN
/// server listed, with the next ones as fallbacks; and a TURN relay last, only when ``usesTURN`` is on. TURN is off
/// by default: a relay carries the media through a server, so an app turns it on only once it knows direct paths fail
/// for its people.
///
/// ```swift
/// let policy = ICEPolicy(servers: [
///     ICEServer(urls: ["stun:stun.example.com:3478"])!,     // tried first
///     ICEServer(urls: ["stun:stun.example.net:3478"])!,     // the fallback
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

    /// The STUN and TURN servers, STUN ones in the order they're preferred: the first is asked first, the rest are
    /// fallbacks.
    public var servers: [ICEServer]
    /// Whether STUN servers are asked for this device's public address.
    public var usesSTUN: Bool
    /// Whether TURN servers may relay the media. Off by default.
    public var usesTURN: Bool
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
    ///   - servers: The STUN and TURN servers; STUN ones in the order they're preferred.
    ///   - usesSTUN: Whether STUN servers are asked; on by default.
    ///   - usesTURN: Whether TURN servers may relay the media; off by default.
    ///   - gatheringWhileRinging: Whether a ringing call may gather before it's accepted; only a contact's by default.
    ///   - bundlesCandidates: Whether an offer or answer waits briefly to carry its candidates; on by default.
    ///   - maximumIPv6Networks: The most networks IPv6 candidates are gathered on; three by default.
    public init(
        servers: [ICEServer] = [],
        usesSTUN: Bool = true,
        usesTURN: Bool = false,
        gatheringWhileRinging: GatheringWhileRinging = .contactsOnly,
        bundlesCandidates: Bool = true,
        maximumIPv6Networks: Int = 3
    ) {
        self.servers = servers
        self.usesSTUN = usesSTUN
        self.usesTURN = usesTURN
        self.gatheringWhileRinging = gatheringWhileRinging
        self.bundlesCandidates = bundlesCandidates
        self.maximumIPv6Networks = maximumIPv6Networks
    }

    /// The devices' own addresses only: no server hears of the connection.
    public static let direct = ICEPolicy(usesSTUN: false)

    /// The servers a connection asks, in order: the STUN ones while ``usesSTUN`` is on, in the order listed, then the
    /// TURN ones while ``usesTURN`` is on.
    public var iceServers: [ICEServer] {
        let stun = usesSTUN ? servers.filter { $0.kind == .stun } : []
        let turn = usesTURN ? servers.filter { $0.kind == .turn } : []
        return stun + turn
    }

    /// The configuration of a connection under this policy.
    ///
    /// - Parameter gathersAhead: Whether it gathers before a description is set, as a call that rings here may.
    public func configuration(gathersAhead: Bool) -> PeerConnectionConfiguration {
        PeerConnectionConfiguration(
            iceServers: iceServers,
            candidatePoolSize: gathersAhead ? 1 : 0,
            maximumIPv6Networks: maximumIPv6Networks
        )
    }

    /// Whether a call from `peer` may gather candidates while it rings, before it's accepted.
    public func mayGatherWhileRinging(for peer: PeerTrust) -> Bool {
        gatheringWhileRinging == .contactsOnly && peer == .contact
    }

    /// `candidates` in the order they're offered: the devices' own addresses first, IPv6 before IPv4 and hidden ones
    /// after both; then those found while checking; then public addresses from STUN, IPv6 first; relays last. UDP
    /// goes before TCP, and candidates otherwise alike keep their order.
    public func ordered(_ candidates: [ICECandidate]) -> [ICECandidate] {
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
