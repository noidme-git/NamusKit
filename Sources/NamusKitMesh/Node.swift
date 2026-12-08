import Foundation
import NamusKitCore
import NamusKitIdentity

/// This device's place in the mesh, as plain state that moves only when it's told something: a link opened, a
/// datagram arrived, the app sent a message, or time passed.
///
/// It never waits, sleeps or reads a clock, so a test can run many nodes by hand on one timeline. ``Mesh`` runs one
/// for the app: it passes in what the radio reports and the time, writes the datagrams it queues, and hands on what
/// it delivers.
///
/// The rules, in the order a packet meets them:
///
/// 1. A packet from this device itself, under its current or a recent peer ID, is dropped.
/// 2. A packet whose timestamp is further from this device's clock than the packet lifetime is dropped as stale.
/// 3. A packet seen before is dropped. If its relay is still waiting and this device has more than two neighbours, a
///    neighbour has sent it on already, so the relay is called off.
/// 4. An announce whose signature doesn't check, that comes from this device's own identity, that's older than the
///    last one from its identity, or that claims a peer ID another identity holds, is dropped, and not relayed.
/// 5. A message is delivered when it's a broadcast or addressed to this device, and its signature checks against its
///    sender's announce. One that comes before its sender's announce waits for it, for an announce interval. One whose
///    signature doesn't check against a known sender is dropped, and not relayed.
/// 6. A packet with hops left is relayed, after a random delay, on every link but the one it came by, once per
///    neighbour. A broadcast is relayed with a chance that falls as neighbours grow; a packet addressed to another
///    device always is, and only over the link to it when that device is a neighbour.
struct Node: Sendable {
    /// What a node has to hand on since it was last asked.
    struct Outputs: Sendable {
        /// Messages for the app, in the order they arrived.
        var messages: [Mesh.Message] = []
        /// Links with datagrams queued, in the order they were queued.
        var readyLinks: [Mesh.LinkID] = []
        /// Whether the peers have changed.
        var peersChanged = false
    }

    struct Link: Sendable {
        var maximumDatagramLength: Int
        var queue: LinkQueue
        /// The identity whose own announce came over the link, so the link leads straight to it.
        var peer: Fingerprint?
        /// Links sorted by this go in the order they opened.
        var order: Int
    }

    struct ScheduledRelay: Sendable {
        var due: Duration
        var packet: Packet
        var ingress: Mesh.LinkID
    }

    struct HeldMessage: Sendable {
        var packet: Packet
        var payload: Data
        var expiry: Duration
    }

    /// The most packet IDs remembered to drop copies.
    static let seenCapacity = 8_192
    /// The most relays waiting at once; more are dropped.
    static let maximumScheduledRelays = 1_024
    /// The most messages waiting for their sender's announce.
    static let maximumHeldMessages = 64

    let identity: Identity
    let fingerprint: Fingerprint
    let policy: Mesh.Policy
    var announcement: Data
    var random: Randomness
    let log: Log

    private(set) var isRunning = false
    var peerID: PeerID
    var retiredPeerIDs: [PeerID: Duration] = [:]
    var nextAnnounce: Duration?
    var nextRotation: Duration?

    var links: [Mesh.LinkID: Link] = [:]
    var linksOpened = 0
    var peerTable: PeerTable
    var seen: SeenPackets
    var reassembly: Reassembly
    var relays: [UInt64: ScheduledRelay] = [:]
    var held: [HeldMessage] = []
    var outputs = Outputs()

    init(identity: Identity, announcement: Data, policy: Mesh.Policy, random: Randomness, log: Log) {
        self.identity = identity
        fingerprint = identity.fingerprint
        self.policy = policy
        self.announcement = announcement
        self.random = random
        self.log = log
        peerID = PeerID(rawValue: 0)
        peerTable = PeerTable(retiredIDLifetime: policy.peerTimeout)
        seen = SeenPackets(capacity: Self.seenCapacity, lifetime: policy.packetLifetime * 2)
        reassembly = Reassembly(maximumPacketLength: policy.maximumPacketLength, timeout: policy.fragmentTimeout)
    }

    // MARK: Running

    /// Starts with a new peer ID. Links are opened afterwards, as the radio reports them.
    mutating func start(at now: Moment) {
        guard !isRunning else { return }
        isRunning = true
        peerID = makePeerID()
        nextAnnounce = now.elapsed + jitteredAnnounceInterval()
        nextRotation = policy.peerIDLifetime.map { now.elapsed + $0 }
    }

    /// Forgets every link, peer and packet.
    mutating func stop() {
        guard isRunning else { return }
        isRunning = false
        if !peerTable.isEmpty {
            outputs.peersChanged = true
        }
        links.removeAll()
        peerTable.removeAll()
        seen.removeAll()
        reassembly.removeAll()
        relays.removeAll()
        held.removeAll()
        retiredPeerIDs.removeAll()
        nextAnnounce = nil
        nextRotation = nil
        outputs.readyLinks.removeAll()
    }

    /// Replaces what this device announces, and announces it at once.
    mutating func setAnnouncement(_ data: Data, at now: Moment) throws(MeshError) {
        guard data.count <= Mesh.maximumAnnouncementLength else {
            throw .payloadTooLarge(length: data.count, maximum: Mesh.maximumAnnouncementLength)
        }
        announcement = data
        guard isRunning else { return }
        announce(on: orderedLinkIDs(), at: now)
        nextAnnounce = now.elapsed + jitteredAnnounceInterval()
    }

    // MARK: Links

    /// Takes a link the radio opened, and announces this device on it.
    mutating func openLink(_ link: Mesh.LinkID, maximumDatagramLength: Int, at now: Moment) {
        guard isRunning else { return }
        if links[link] != nil {
            links[link]?.maximumDatagramLength = maximumDatagramLength
            return
        }
        guard maximumDatagramLength > Datagram.fragmentHeaderLength else {
            log.warning("Ignored a link whose datagrams hold \(maximumDatagramLength) bytes")
            return
        }
        linksOpened += 1
        links[link] = Link(
            maximumDatagramLength: maximumDatagramLength,
            queue: LinkQueue(capacity: policy.linkQueueCapacity),
            peer: nil,
            order: linksOpened
        )
        announce(on: [link], at: now)
    }

    /// Forgets a link the radio closed, what was queued on it and what came over it in pieces. A peer whose last
    /// link it was leaves.
    mutating func closeLink(_ link: Mesh.LinkID, at now: Moment) {
        guard let closed = links.removeValue(forKey: link) else { return }
        reassembly.removeAll(over: link)
        outputs.readyLinks.removeAll { $0 == link }
        if let peer = closed.peer, !links.values.contains(where: { $0.peer == peer }) {
            peerTable.remove(peer, at: now.elapsed)
            outputs.peersChanged = true
        }
    }

    /// Closes every link, as when the radio stops being available.
    mutating func closeAllLinks(at now: Moment) {
        for link in orderedLinkIDs() {
            closeLink(link, at: now)
        }
    }

    /// The next datagram to write on `link`, if any is queued.
    mutating func nextDatagram(for link: Mesh.LinkID) -> Data? {
        links[link]?.queue.dequeue()
    }

    // MARK: Sending

    /// Signs and queues a message to `recipient`, or to everyone when it's nil.
    mutating func send(_ payload: Data, to recipient: Fingerprint?, at now: Moment) throws(MeshError) {
        guard isRunning else { throw .notRunning }
        guard payload.count <= policy.maximumMessageLength else {
            throw .payloadTooLarge(length: payload.count, maximum: policy.maximumMessageLength)
        }
        guard !links.isEmpty else { throw .notConnected }
        var recipientID: PeerID?
        if let recipient {
            guard let record = peerTable.record(for: recipient) else { throw .peerUnreachable }
            recipientID = record.peerID
        }
        let packet = try makePacket(
            kind: .message,
            recipient: recipientID,
            content: MessageContent.encoded(payload),
            at: now
        )
        let destinations = targets(for: packet, excluding: nil, at: now.elapsed)
        guard !destinations.isEmpty else { throw .notConnected }
        guard transmit(packet, on: destinations, urgency: .local) > 0 else { throw .congested }
    }

    // MARK: Outputs

    /// What the node has to hand on, emptied as it's taken.
    mutating func takeOutputs() -> Outputs {
        defer { outputs = Outputs() }
        return outputs
    }

    /// The peers known now, ordered by fingerprint.
    var peers: [Mesh.Peer] {
        let bound = boundPeers
        return peerTable.records.values
            .sorted { $0.identity.fingerprint < $1.identity.fingerprint }
            .map { record in
                Mesh.Peer(
                    identity: record.identity,
                    announcement: record.announcement,
                    hopCount: bound.contains(record.identity.fingerprint) ? 1 : record.hopCount
                )
            }
    }

    // MARK: For tests

    /// How many packets are waiting for fragments.
    var fragmentedPacketCount: Int {
        reassembly.count
    }

    /// How many relays are waiting for their delay.
    var scheduledRelayCount: Int {
        relays.count
    }

    /// How many messages are waiting for their sender's announce.
    var heldMessageCount: Int {
        held.count
    }
}
