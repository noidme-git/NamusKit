/// How long an offer or answer waits to carry the candidates gathered for it, never as long as gathering takes to
/// complete: a STUN server that never answers can hold completion for tens of seconds.
///
/// It goes once it has what a call needs, and a moment more for candidates arriving with them:
/// - the device's own addresses, which every network gives together as gathering starts;
/// - with STUN, the first public address a server reports, except on a network without IPv4, where none comes, as
///   IPv6 needs no address translation to see through;
/// - with a TURN server, the first relay address;
///
/// and never later than ``cap(for:)``. A connection that may use relays only gathers no address of its own, so its
/// first relay address is all it needs. A connection that gathered ahead hands its candidates over in one burst as its
/// description is set, so it settles faster and never waits for a public address its pool didn't get in time.
struct GatheringWait {
    /// What the servers add to the device's own addresses.
    enum Servers: Hashable {
        case none
        case stun
        case relay
    }

    /// Candidates this close together count as one batch.
    static let settleTime = Duration.milliseconds(100)
    /// A pool's burst comes within milliseconds.
    static let pooledSettleTime = Duration.milliseconds(20)
    /// The longest a pooled description waits for its burst, from the moment it's set.
    static let burstCap = Duration.seconds(1)

    /// The longest a description waits: a STUN server answers in one round trip, a TURN server in two.
    static func cap(for servers: Servers) -> Duration {
        servers == .relay ? .seconds(2) : .seconds(1)
    }

    let servers: Servers
    /// Whether the connection gathered ahead of the description.
    let isPooled: Bool
    /// Whether the connection may use relay candidates only
    /// (``PeerConnectionConfiguration/TransportPolicy/relayOnly``).
    let relaysOnly: Bool
    private(set) var hosts = 0
    private(set) var ipv4Hosts = 0
    private(set) var publicAddresses = 0
    private(set) var relays = 0

    /// A wait for a connection made with `iceServers`, that may use relay candidates only when `relaysOnly` is on.
    init(iceServers: [ICEServer], isPooled: Bool, relaysOnly: Bool = false) {
        if iceServers.contains(where: { $0.kind == .turn }) {
            servers = .relay
        } else if iceServers.contains(where: { $0.kind == .stun }) {
            servers = .stun
        } else {
            servers = .none
        }
        self.isPooled = isPooled
        self.relaysOnly = relaysOnly
    }

    /// Counts a candidate the connection offers.
    mutating func add(_ candidate: ICECandidate) {
        switch candidate.kind {
        case .host:
            hosts += 1
            if candidate.addressFamily == .ipv4 {
                ipv4Hosts += 1
            }
        case .serverReflexive:
            publicAddresses += 1
        case .relay:
            relays += 1
        case .peerReflexive:
            break
        }
    }

    /// Whether the first candidates are in: the device's own addresses, or a relay's when it may use relays only.
    var hasFirstCandidates: Bool {
        relaysOnly ? relays > 0 : hosts > 0
    }

    /// Whether the device's own addresses are in, with what the servers add; a relay address, relays only.
    var hasWhatTheCallNeeds: Bool {
        guard !relaysOnly else { return relays > 0 }
        guard hosts > 0 else { return false }
        switch servers {
        case .none: return true
        case .stun: return publicAddresses > 0 || ipv4Hosts == 0
        case .relay: return relays > 0
        }
    }

    /// How much longer the description waits: zero means it goes now.
    ///
    /// - Parameters:
    ///   - elapsed: The time since gathering began (the pool's, for a pooled connection).
    ///   - quiet: The time since the last candidate, or since gathering began before any came.
    ///   - sinceDescription: The time since the description was set.
    func wait(elapsed: Duration, quiet: Duration, sinceDescription: Duration) -> Duration {
        let settle = isPooled ? Self.pooledSettleTime : Self.settleTime
        guard hasFirstCandidates || !isPooled else {
            return max(.zero, Self.burstCap - sinceDescription)
        }
        let untilCap = Self.cap(for: servers) - elapsed
        guard untilCap > .zero else {
            return isPooled ? max(.zero, settle - quiet) : .zero
        }
        guard hasWhatTheCallNeeds else { return untilCap }
        return max(.zero, min(untilCap, settle - quiet))
    }
}
