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
/// The rules, in the order a frame meets them:
///
/// 1. A link leads straight to an identity only once that identity has answered the challenge this device sent on
///    that link. Challenges and proofs stay on their link.
/// 2. A packet from this device itself, under its current or a recent peer ID, is dropped.
/// 3. A packet whose timestamp is further from this device's clock than the packet lifetime is dropped as stale.
/// 4. A copy of a packet already taken is dropped. If its relay is still waiting, the neighbour it came from is left
///    out of the relay, and the relay is called off once every neighbour it would go to has sent a copy.
/// 5. An announce whose signature doesn't check, whose peer ID isn't derived from its identity, that comes from this
///    device's own identity, or that's older than the last one from its identity, is dropped, and not relayed.
/// 6. A message whose signature checks against its sender's announce is delivered when it's a broadcast or addressed
///    to this device. One that comes before its sender's announce waits for it, for a peer timeout, and is neither
///    delivered nor relayed until its signature checks. One whose signature doesn't check is dropped, and not
///    relayed.
/// 7. A packet with hops left is relayed, after a random delay, on every link but those a copy came by, once per
///    neighbour. A broadcast is relayed with a chance that falls as neighbours grow; a packet addressed to another
///    device always is, and only over the link to it when that device is a neighbour.
///
/// Only packets that pass their checks are remembered as taken, so a forged copy can't stand in for the real one.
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
        /// The challenge this device sent on the link.
        var challenge: LinkChallenge
        /// Whether this device has answered the other end's challenge; it answers one per link.
        var hasAnsweredChallenge = false
        /// The identity that proved it's at the other end of the link.
        var peer: Fingerprint?
        /// Links sorted by this go in the order they opened.
        var order: Int
    }

    struct ScheduledRelay: Sendable {
        var due: Duration
        var packet: Packet
        /// The links copies came by, and the identities they came from: the relay leaves them out.
        var skippedLinks: Set<Mesh.LinkID>
        var skippedPeers: Set<Fingerprint>
    }

    struct HeldMessage: Sendable {
        var packet: Packet
        var payload: Data
        var ingress: Mesh.LinkID
        var expiry: Duration
    }

    /// The most packets remembered to drop copies.
    static let seenCapacity = 8_192
    /// The most relays waiting at once; more are dropped.
    static let maximumScheduledRelays = 1_024
    /// The most messages waiting for their sender's announce.
    static let maximumHeldMessages = 64

    let identity: Identity
    let fingerprint: Fingerprint
    let policy: Mesh.Policy
    var announcement: Data
    var random: any RandomNumberGenerator & Sendable
    let log: Log

    private(set) var isRunning = false
    var peerID: PeerID
    /// The nonce ``peerID`` is derived from, carried in every announce.
    var peerIDNonce: Data
    var retiredPeerIDs: [PeerID: Duration] = [:]
    var nextAnnounce: Duration?
    var nextRotation: Duration?
    /// The latest timestamp put on a packet, so they never go back while the device's clock does.
    var lastTimestamp: UInt64 = 0

    var links: [Mesh.LinkID: Link] = [:]
    var linksOpened = 0
    var peerTable: PeerTable
    var seen: SeenPackets
    var reassembly: Reassembly
    var relays: [Packet.Key: ScheduledRelay] = [:]
    var held: [HeldMessage] = []
    /// For each link, how many frames that came over it failed their checks since the last report: the first was
    /// logged as a warning, the rest wait for the report the next announce brings.
    var rejectedFrames: [Mesh.LinkID: Int] = [:]
    var outputs = Outputs()

    /// Creates a node; its policy is held to the bounds the policy documents. It logs under its mesh's category,
    /// "mesh".
    init(
        identity: Identity,
        announcement: Data,
        policy: Mesh.Policy,
        random: some RandomNumberGenerator & Sendable,
        log: Log
    ) {
        let policy = policy.bounded()
        self.identity = identity
        fingerprint = identity.fingerprint
        self.policy = policy
        self.announcement = announcement
        self.random = random
        var log = log
        log.category = "mesh"
        self.log = log
        peerID = PeerID(rawValue: 0)
        peerIDNonce = Data()
        peerTable = PeerTable(
            capacity: policy.maximumPeers,
            retiredIDLifetime: policy.peerTimeout,
            hopCountLifetime: policy.peerTimeout
        )
        seen = SeenPackets(capacity: Self.seenCapacity, lifetime: policy.packetLifetime * 2)
        reassembly = Reassembly(maximumPacketLength: policy.maximumPacketLength, timeout: policy.fragmentTimeout)
    }

    // MARK: Running

    /// Starts with a new peer ID. Links are opened afterwards, as the radio reports them.
    mutating func start(at now: Moment) {
        guard !isRunning else { return }
        isRunning = true
        takeNewPeerID()
        nextAnnounce = now.elapsed + jitteredAnnounceInterval()
        nextRotation = policy.peerIDLifetime.map { now.elapsed + $0 }
    }

    /// Forgets every link, peer and packet.
    mutating func stop() {
        guard isRunning else { return }
        isRunning = false
        reportRejectedFrames()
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
            log.warning("""
                Refused an announcement of \(data.count) bytes, over the \(Mesh.maximumAnnouncementLength) allowed
                """)
            throw .payloadTooLarge(length: data.count, maximum: Mesh.maximumAnnouncementLength)
        }
        announcement = data
        log.notice("Changed the announcement\(public: isRunning ? ": announcing it now" : "")")
        guard isRunning else { return }
        announceOnEveryLink(at: now)
    }

    // MARK: Links

    /// Takes a link the radio opened, challenges the device at its other end to prove who it is, and announces this
    /// device on it.
    mutating func openLink(_ link: Mesh.LinkID, maximumDatagramLength: Int, at now: Moment) {
        guard isRunning else { return }
        if links[link] != nil {
            links[link]?.maximumDatagramLength = maximumDatagramLength
            log.debug("The datagrams on \(redacted: link) now hold \(maximumDatagramLength) bytes")
            return
        }
        guard maximumDatagramLength > Datagram.fragmentHeaderLength else {
            log.warning("Ignored a link whose datagrams hold \(maximumDatagramLength) bytes")
            return
        }
        linksOpened += 1
        let challenge = LinkChallenge(nonce: random.bytes(count: LinkChallenge.nonceLength))
        links[link] = Link(
            maximumDatagramLength: maximumDatagramLength,
            queue: LinkQueue(capacity: policy.linkQueueCapacity),
            challenge: challenge,
            order: linksOpened
        )
        enqueue(challenge.encoded(), on: link, urgency: .control)
        log.debug("""
            Opened \(redacted: link), with datagrams of \(maximumDatagramLength) bytes: challenging the device at its \
            other end, and announcing
            """)
        announce(on: [link], at: now)
    }

    /// Forgets a link the radio closed, what was queued on it and what came over it in pieces. A peer whose last
    /// link it was stays known, no longer as a neighbour, for a peer timeout from now: other devices may still reach
    /// it, and its next announce through them keeps it.
    mutating func closeLink(_ link: Mesh.LinkID, at now: Moment) {
        guard let closed = links.removeValue(forKey: link) else { return }
        reassembly.removeAll(over: link)
        outputs.readyLinks.removeAll { $0 == link }
        log.debug("Closed \(redacted: link)")
        if let peer = closed.peer, !links.values.contains(where: { $0.peer == peer }) {
            peerTable.touch(peer, at: now.elapsed)
            outputs.peersChanged = true
            log.debug("\(redacted: peer.rawRepresentation) is no longer a neighbour")
        }
    }

    /// Closes every link and forgets every peer, as when the radio stops being available: nothing is in reach.
    mutating func closeAllLinks(at now: Moment) {
        let linkCount = links.count
        let peerCount = peerTable.records.count
        for link in orderedLinkIDs() {
            closeLink(link, at: now)
        }
        for peer in Array(peerTable.records.keys) {
            peerTable.remove(peer, at: now.elapsed)
            outputs.peersChanged = true
        }
        log.debug("Closed \(linkCount) link(s) and forgot \(peerCount) peer(s): nothing is in reach")
    }

    /// The next datagram to write on `link`, if any is queued.
    mutating func nextDatagram(for link: Mesh.LinkID) -> Data? {
        links[link]?.queue.dequeue()
    }

    // MARK: Sending

    /// Signs and queues a message to `recipient`, or to everyone when it's nil.
    mutating func send(_ payload: Data, to recipient: Fingerprint?, at now: Moment) throws(MeshError) {
        let kind = recipient == nil ? "broadcast" : "message"
        do throws(MeshError) {
            let linkCount = try queueMessage(payload, to: recipient, at: now)
            if let recipient {
                log.info("Queued a message for \(redacted: recipient.rawRepresentation) on \(linkCount) link(s)")
            } else {
                log.info("Queued a broadcast on \(linkCount) link(s)")
            }
        } catch .payloadTooLarge(let length, let maximum) {
            log.warning("Refused a \(public: kind) of \(length) bytes, over the \(maximum) allowed")
            throw .payloadTooLarge(length: length, maximum: maximum)
        } catch {
            log.error("Couldn't send a \(public: kind): \(error)")
            throw error
        }
    }

    /// Signs and queues a message to `recipient`, or to everyone when it's nil, and gives how many links it's queued
    /// on.
    private mutating func queueMessage(
        _ payload: Data,
        to recipient: Fingerprint?,
        at now: Moment
    ) throws(MeshError) -> Int {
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
        let destinations = targets(for: packet, skippingLinks: [], peers: [], at: now.elapsed)
        guard !destinations.isEmpty else { throw .notConnected }
        let queued = transmit(packet, on: destinations, urgency: .local)
        guard queued > 0 else { throw .congested }
        return queued
    }

    // MARK: Outputs

    /// What the node has to hand on, emptied as it's taken.
    mutating func takeOutputs() -> Outputs {
        defer { outputs = Outputs() }
        return outputs
    }

    /// The peers known now, ordered by fingerprint. A peer is a neighbour, one hop away, only while a link it proved
    /// it's at the other end of is open; any other is at least two hops away, whatever its announces said.
    var peers: [Mesh.Peer] {
        let bound = boundPeers
        return peerTable.records.values
            .sorted { $0.identity.fingerprint < $1.identity.fingerprint }
            .map { record in
                Mesh.Peer(
                    identity: record.identity,
                    announcement: record.announcement,
                    hopCount: bound.contains(record.identity.fingerprint) ? 1 : max(2, record.hopCount)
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
