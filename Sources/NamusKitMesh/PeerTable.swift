import Foundation
import NamusKitIdentity

/// The peers known from their announces, by fingerprint, and the peer IDs each holds or held.
///
/// An announce is taken when its signature checks and its peer ID is derived from its identity (the caller checks
/// both), and it's newer than the last one taken from the same identity. So nobody can take over a peer ID another
/// device holds, and an old announce arriving late can't move a peer back to an ID it left. An ID a peer leaves stays
/// its own for a while, so packets it sent just before it changed are still known as its.
///
/// The table holds at most `capacity` peers. A new one takes the place of the farthest peer that isn't protected, the
/// one heard longest ago among equals, or is refused when it's farther than all of them.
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

    /// Takes a checked announce that came `hopCount` hops. `protected` peers, those linked directly, are never removed
    /// to make room.
    mutating func accept(
        _ content: AnnounceContent,
        hopCount: Int,
        timestamp: UInt64,
        protecting protected: Set<Fingerprint>,
        at now: Duration
    ) -> Outcome {
        removeExpiredRetiredIDs(at: now)
        let (identity, announcement, peerID) = (content.identity, content.announcement, content.peerID)
        let announcer = identity.fingerprint
        guard var record = records[announcer] else {
            guard makeRoom(forPeerAt: hopCount, protecting: protected, at: now) else { return .refused }
            records[announcer] = Record(
                identity: identity,
                announcement: announcement,
                peerID: peerID,
                hopCount: hopCount,
                hopCountExpiry: now + hopCountLifetime,
                lastHeard: now,
                announcedAt: timestamp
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

    /// Makes room for a new peer `hopCount` hops away, if the table is full; returns whether there's room.
    private mutating func makeRoom(
        forPeerAt hopCount: Int,
        protecting protected: Set<Fingerprint>,
        at now: Duration
    ) -> Bool {
        guard records.count >= capacity else { return true }
        let candidates = records.values.filter { !protected.contains($0.identity.fingerprint) }
        let farthest = candidates.max { lhs, rhs in
            lhs.hopCount != rhs.hopCount ? lhs.hopCount < rhs.hopCount : lhs.lastHeard > rhs.lastHeard
        }
        guard let farthest, farthest.hopCount >= hopCount else { return false }
        remove(farthest.identity.fingerprint, at: now)
        return true
    }

    private mutating func removeExpiredRetiredIDs(at now: Duration) {
        retired = retired.filter { $0.value.expiry > now }
    }
}
