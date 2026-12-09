import Foundation
import NamusKitIdentity

/// The peers known from their announces, by fingerprint, and the peer IDs each holds or held.
///
/// An announce is taken when its signature checks and its peer ID is derived from its identity (the caller checks
/// both), and it's newer than the last one taken from the same identity. So nobody can take over a peer ID another
/// device holds, and an old announce arriving late can't move a peer back to an ID it left. An ID a peer leaves stays
/// its own for a while, so packets it sent just before it changed are still known as its.
///
/// The table holds at most `capacity` peers, and shares that room fairly among the neighbours announces come through:
/// hop counts are the announcer's word, and identities cost nothing to make, so one device in range could otherwise
/// fill the table with peers that look closer than every real one. A peer counts against the neighbour at the other
/// end of the link its announce came over: the identity that link proved, or the link itself when it proved none (see
/// `Neighborhood`). So a device linked twice, as Bluetooth devices often are, that proves one identity on both links
/// has one share, and any device has at most one share for each link it opens: what a flooder can take is bounded by
/// its links, not its identities. When the table is full, a new peer is refused when its neighbour already holds its
/// share, the capacity divided by the neighbours, of the peers not linked directly. Otherwise it takes the place of a
/// peer from the neighbour holding the most: the one heard longest ago, the farthest among equals. So a neighbour's
/// peers make room for another's only while it holds at least as many.
struct PeerTable: Sendable {
    struct Record: Sendable, Hashable {
        var identity: PublicIdentity
        var announcement: Data
        var peerID: PeerID
        /// The fewest hops an announce has taken lately.
        var hopCount: Int
        /// When a longer route may replace ``hopCount``, if no announce has come by a route as short before then.
        var hopCountExpiry: Duration
        /// When the latest announce was taken, or the peer's last link closed, on the mesh's monotonic clock.
        var lastHeard: Duration
        /// The latest announce's timestamp, in milliseconds since 1970.
        var announcedAt: UInt64
        /// The link the announce that set ``hopCount`` came over: the peer counts against the neighbour at its other
        /// end when room is shared.
        var ingress: Mesh.LinkID
    }

    /// How an announce came: over which link, and how many hops it took.
    struct Route: Sendable, Hashable {
        var link: Mesh.LinkID
        var hopCount: Int
    }

    enum Outcome: Sendable, Hashable {
        /// A peer not known before.
        case added
        /// A known peer whose announcement or distance changed.
        case changed
        /// A known peer, as it was, heard again.
        case unchanged
        /// Older than the latest announce taken from the same identity.
        case stale
        /// A new peer the full table has no room for.
        case refused
    }

    private(set) var records: [Fingerprint: Record] = [:]
    private var holders: [PeerID: Fingerprint] = [:]
    private var retired: [PeerID: (fingerprint: Fingerprint, expiry: Duration)] = [:]

    /// The most peers the table holds.
    let capacity: Int
    /// How long a peer ID a peer has left stays its own.
    let retiredIDLifetime: Duration
    /// How long the fewest hops seen stands against announces that came by longer routes.
    let hopCountLifetime: Duration

    init(capacity: Int, retiredIDLifetime: Duration, hopCountLifetime: Duration) {
        self.capacity = max(1, capacity)
        self.retiredIDLifetime = retiredIDLifetime
        self.hopCountLifetime = hopCountLifetime
    }

    var isEmpty: Bool {
        records.isEmpty
    }

    func record(for fingerprint: Fingerprint) -> Record? {
        records[fingerprint]
    }

    /// The identity that holds `peerID` now, or held it lately.
    func fingerprint(holding peerID: PeerID, at now: Duration) -> Fingerprint? {
        if let holder = holders[peerID] {
            return holder
        }
        guard let retiredID = retired[peerID], retiredID.expiry > now else { return nil }
        return retiredID.fingerprint
    }

    /// Takes a checked announce that came by `route`. The peers linked directly in `neighborhood` are never removed to
    /// make room, and don't count against any neighbour's share.
    mutating func accept(
        _ content: AnnounceContent,
        timestamp: UInt64,
        route: Route,
        neighborhood: Neighborhood,
        at now: Duration
    ) -> Outcome {
        removeExpiredRetiredIDs(at: now)
        let (identity, announcement, peerID) = (content.identity, content.announcement, content.peerID)
        let (link, hopCount) = (route.link, route.hopCount)
        let announcer = identity.fingerprint
        guard var record = records[announcer] else {
            guard makeRoom(forPeerOver: link, in: neighborhood, at: now) else { return .refused }
            records[announcer] = Record(
                identity: identity,
                announcement: announcement,
                peerID: peerID,
                hopCount: hopCount,
                hopCountExpiry: now + hopCountLifetime,
                lastHeard: now,
                announcedAt: timestamp,
                ingress: link
            )
            holders[peerID] = announcer
            retired[peerID] = nil
            return .added
        }
        let movesID = record.peerID != peerID
        guard timestamp > record.announcedAt || (timestamp == record.announcedAt && !movesID) else {
            return .stale
        }
        if movesID {
            holders[record.peerID] = nil
            retired[record.peerID] = (announcer, now + retiredIDLifetime)
            retired[peerID] = nil
            holders[peerID] = announcer
        }
        let isChanged = record.announcement != announcement
        let oldHopCount = record.hopCount
        // Announces race along every route, and the first copy to arrive is the one taken. Keeping the fewest hops
        // seen lately stops the distance flickering as the winning route changes from one announce to the next.
        if hopCount <= record.hopCount || now >= record.hopCountExpiry {
            record.hopCount = hopCount
            record.hopCountExpiry = now + hopCountLifetime
            record.ingress = link
        }
        record.announcement = announcement
        record.peerID = peerID
        record.lastHeard = now
        record.announcedAt = timestamp
        records[announcer] = record
        return isChanged || record.hopCount != oldHopCount ? .changed : .unchanged
    }

    /// Notes that a peer was heard of now without an announce, as when its last link closes: it stays for a timeout
    /// from now.
    mutating func touch(_ fingerprint: Fingerprint, at now: Duration) {
        records[fingerprint]?.lastHeard = now
    }

    /// Forgets a peer. Its peer ID stays its own for a while, as when it changes it.
    mutating func remove(_ fingerprint: Fingerprint, at now: Duration) {
        guard let record = records.removeValue(forKey: fingerprint) else { return }
        holders[record.peerID] = nil
        retired[record.peerID] = (fingerprint, now + retiredIDLifetime)
    }

    mutating func removeAll() {
        records.removeAll()
        holders.removeAll()
        retired.removeAll()
    }

    /// Makes room for a new peer whose announce came over `link`, if the table is full; returns whether there's room.
    private mutating func makeRoom(
        forPeerOver link: Mesh.LinkID,
        in neighborhood: Neighborhood,
        at now: Duration
    ) -> Bool {
        guard records.count >= capacity else { return true }
        let byNeighbor = Dictionary(
            grouping: records.values.filter { !neighborhood.peers.contains($0.identity.fingerprint) },
            by: { neighborhood.neighbor(over: $0.ingress) }
        )
        let share = max(1, capacity / max(1, neighborhood.count))
        guard byNeighbor[neighborhood.neighbor(over: link), default: []].count < share else { return false }
        let evicted = byNeighbor.values
            .compactMap { peers in peers.max(by: Self.staysLonger).map { (count: peers.count, peer: $0) } }
            .max { lhs, rhs in
                lhs.count != rhs.count ? lhs.count < rhs.count : Self.staysLonger(lhs.peer, rhs.peer)
            }
        guard let evicted else { return false }
        remove(evicted.peer.identity.fingerprint, at: now)
        return true
    }

    /// Whether `lhs` keeps its place over `rhs` when room is made: it was heard more lately, or as lately and is
    /// nearer. Neither is linked directly, so each is at least two hops away whatever its announces said.
    private static func staysLonger(_ lhs: Record, _ rhs: Record) -> Bool {
        if lhs.lastHeard != rhs.lastHeard {
            return lhs.lastHeard > rhs.lastHeard
        }
        let (lhsHops, rhsHops) = (max(2, lhs.hopCount), max(2, rhs.hopCount))
        if lhsHops != rhsHops {
            return lhsHops < rhsHops
        }
        return lhs.identity.fingerprint < rhs.identity.fingerprint
    }

    private mutating func removeExpiredRetiredIDs(at now: Duration) {
        retired = retired.filter { $0.value.expiry > now }
    }
}
