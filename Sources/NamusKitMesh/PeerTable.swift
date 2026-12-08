import Foundation
import NamusKitIdentity

/// The peers known from their announces, by fingerprint, and the peer IDs each holds or held.
///
/// An announce is taken when its signature checks (the caller checks it), it's newer than the last one taken from the
/// same identity, and its peer ID isn't held by another identity. So an old announce replayed can't move a peer back
/// to an ID it left, and nobody can take over a peer ID another device holds. An ID a peer leaves stays its own for a
/// while, so packets it sent just before it changed are still known as its.
struct PeerTable: Sendable {
    struct Record: Sendable, Hashable {
        var identity: PublicIdentity
        var announcement: Data
        var peerID: PeerID
        /// Hops from this device, as the latest announce taken travelled.
        var hopCount: Int
        /// When the latest announce was taken, on the mesh's monotonic clock.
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
        /// The peer ID is held by another identity.
        case conflict
    }

    private(set) var records: [Fingerprint: Record] = [:]
    private var holders: [PeerID: Fingerprint] = [:]
    private var retired: [PeerID: (fingerprint: Fingerprint, expiry: Duration)] = [:]

    /// How long a peer ID a peer has left stays its own.
    let retiredIDLifetime: Duration

    init(retiredIDLifetime: Duration) {
        self.retiredIDLifetime = retiredIDLifetime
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

    /// Takes a checked announce.
    mutating func accept(
        _ content: AnnounceContent,
        from peerID: PeerID,
        hopCount: Int,
        timestamp: UInt64,
        at now: Duration
    ) -> Outcome {
        removeExpiredRetiredIDs(at: now)
        let (identity, announcement) = (content.identity, content.announcement)
        let announcer = identity.fingerprint
        if let holder = fingerprint(holding: peerID, at: now), holder != announcer {
            return .conflict
        }
        guard var record = records[announcer] else {
            records[announcer] = Record(
                identity: identity,
                announcement: announcement,
                peerID: peerID,
                hopCount: hopCount,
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
        let isChanged = record.announcement != announcement || record.hopCount != hopCount
        record.announcement = announcement
        record.peerID = peerID
        record.hopCount = hopCount
        record.lastHeard = now
        record.announcedAt = timestamp
        records[announcer] = record
        return isChanged ? .changed : .unchanged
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

    private mutating func removeExpiredRetiredIDs(at now: Duration) {
        retired = retired.filter { $0.value.expiry > now }
    }
}
