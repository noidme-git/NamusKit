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

    private struct Link: Sendable {
        var maximumDatagramLength: Int
        var queue: LinkQueue
        /// The identity whose own announce came over the link, so the link leads straight to it.
        var peer: Fingerprint?
        /// Links sorted by this go in the order they opened.
        var order: Int
    }

    private struct ScheduledRelay: Sendable {
        var due: Duration
        var packet: Packet
        var ingress: Mesh.LinkID
    }

    private struct HeldMessage: Sendable {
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

    private let identity: Identity
    private let fingerprint: Fingerprint
    let policy: Mesh.Policy
    private var announcement: Data
    private var random: Randomness
    private let log: Log

    private(set) var isRunning = false
    private(set) var peerID: PeerID
    private var retiredPeerIDs: [PeerID: Duration] = [:]
    private var nextAnnounce: Duration?
    private var nextRotation: Duration?

    private var links: [Mesh.LinkID: Link] = [:]
    private var linksOpened = 0
    private var peerTable: PeerTable
    private var seen: SeenPackets
    private var reassembly: Reassembly
    private var relays: [UInt64: ScheduledRelay] = [:]
    private var held: [HeldMessage] = []
    private var outputs = Outputs()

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

    // MARK: Receiving

    /// Takes a datagram that came over `link`.
    mutating func receive(_ datagram: Data, over link: Mesh.LinkID, at now: Moment) {
        guard isRunning, links[link] != nil else { return }
        switch Datagram(decoding: datagram) {
        case .packet(let bytes):
            receivePacket(bytes, over: link, at: now)
        case .fragment(let fragment):
            if let bytes = reassembly.add(fragment, over: link, at: now.elapsed) {
                receivePacket(bytes, over: link, at: now)
            }
        case nil:
            log.debug("Dropped a datagram that doesn't parse")
        }
    }

    private mutating func receivePacket(_ bytes: Data, over link: Mesh.LinkID, at now: Moment) {
        guard bytes.count <= policy.maximumPacketLength, var packet = Packet(decoding: bytes) else {
            log.debug("Dropped a packet that doesn't parse")
            return
        }
        if isOwn(packet.sender, at: now) {
            _ = seen.insert(packet.id, at: now.elapsed)
            return
        }
        guard isFresh(packet.timestamp, at: now) else {
            log.debug("Dropped a stale packet from \(redacted: packet.sender)")
            return
        }
        guard seen.insert(packet.id, at: now.elapsed) else {
            if neighborCount > 2, relays.removeValue(forKey: packet.id) != nil {
                log.debug("Called off a relay a neighbour made already")
            }
            return
        }
        packet.hopLimit = min(packet.hopLimit, policy.hopLimit)
        let shouldRelay: Bool
        switch packet.kind {
        case .announce:
            shouldRelay = receiveAnnounce(packet, over: link, at: now)
        case .message:
            shouldRelay = receiveMessage(packet, at: now)
        }
        if shouldRelay {
            scheduleRelay(of: packet, from: link, at: now)
        }
    }

    /// Takes an announce; returns whether to relay it.
    private mutating func receiveAnnounce(_ packet: Packet, over link: Mesh.LinkID, at now: Moment) -> Bool {
        guard packet.recipient == nil,
              let content = AnnounceContent(decoding: packet.content),
              packet.isSigned(by: content.identity.verifyingKey)
        else {
            log.debug("Dropped an announce whose signature doesn't check")
            return false
        }
        let peer = content.identity.fingerprint
        guard peer != fingerprint else { return false }
        let outcome = peerTable.accept(
            identity: content.identity,
            announcement: content.announcement,
            peerID: packet.sender,
            hopCount: Int(packet.hopCount) + 1,
            timestamp: packet.timestamp,
            at: now.elapsed
        )
        switch outcome {
        case .stale:
            return false
        case .conflict:
            log.notice("Refused an announce for a peer ID another identity holds")
            return false
        case .added, .changed:
            outputs.peersChanged = true
        case .unchanged:
            break
        }
        if packet.hopCount == 0, links[link]?.peer != peer {
            links[link]?.peer = peer
            outputs.peersChanged = true
        }
        releaseHeldMessages(from: packet.sender, at: now)
        return true
    }

    /// Takes a message; returns whether to relay it.
    private mutating func receiveMessage(_ packet: Packet, at now: Moment) -> Bool {
        guard let payload = MessageContent.payload(decoding: packet.content),
              payload.count <= policy.maximumMessageLength
        else {
            log.debug("Dropped a message that doesn't parse")
            return false
        }
        let isForThisDevice = packet.recipient.map { isOwn($0, at: now) } ?? true
        if let sender = peerTable.fingerprint(holding: packet.sender, at: now.elapsed),
           let record = peerTable.record(for: sender) {
            guard packet.isSigned(by: record.identity.verifyingKey) else {
                log.notice("Dropped a message whose signature doesn't match its sender")
                return false
            }
            if isForThisDevice {
                deliver(packet, payload: payload, from: record.identity)
            }
        } else if isForThisDevice {
            hold(packet, payload: payload, at: now)
        }
        return packet.recipient == nil || !isForThisDevice
    }

    private mutating func deliver(_ packet: Packet, payload: Data, from sender: PublicIdentity) {
        outputs.messages.append(Mesh.Message(
            sender: sender,
            payload: payload,
            isBroadcast: packet.recipient == nil,
            hopCount: Int(packet.hopCount) + 1
        ))
    }

    /// Keeps a message whose sender hasn't announced itself yet, as when the message overtook the announce.
    private mutating func hold(_ packet: Packet, payload: Data, at now: Moment) {
        held.append(HeldMessage(packet: packet, payload: payload, expiry: now.elapsed + policy.announceInterval))
        if held.count > Self.maximumHeldMessages {
            held.removeFirst()
        }
    }

    private mutating func releaseHeldMessages(from sender: PeerID, at now: Moment) {
        guard held.contains(where: { $0.packet.sender == sender }),
              let fingerprint = peerTable.fingerprint(holding: sender, at: now.elapsed),
              let record = peerTable.record(for: fingerprint)
        else { return }
        let released = held.filter { $0.packet.sender == sender }
        held.removeAll { $0.packet.sender == sender }
        for message in released where message.packet.isSigned(by: record.identity.verifyingKey) {
            deliver(message.packet, payload: message.payload, from: record.identity)
        }
    }

    // MARK: Relaying

    private mutating func scheduleRelay(of packet: Packet, from link: Mesh.LinkID, at now: Moment) {
        guard packet.hopLimit > 1 else { return }
        if packet.recipient == nil {
            let probability = policy.relayProbability(neighborCount: neighborCount)
            guard probability >= 1 || random.nextUnit() < probability else { return }
        }
        var relayed = packet
        relayed.hopLimit -= 1
        relayed.hopCount = packet.hopCount == .max ? .max : packet.hopCount + 1
        let delay = random.duration(in: policy.relayDelay)
        guard delay > .zero else {
            sendRelay(relayed, from: link, at: now.elapsed)
            return
        }
        guard relays.count < Self.maximumScheduledRelays else {
            log.debug("Dropped a relay: too many waiting")
            return
        }
        relays[packet.id] = ScheduledRelay(due: now.elapsed + delay, packet: relayed, ingress: link)
    }

    private mutating func sendRelay(_ packet: Packet, from ingress: Mesh.LinkID, at now: Duration) {
        let destinations = targets(for: packet, excluding: ingress, at: now)
        guard !destinations.isEmpty else { return }
        if transmit(packet, on: destinations, urgency: .relayed) < destinations.count {
            log.debug("Dropped a relay on a full link")
        }
    }

    // MARK: Time

    /// When the node next has something to do, if it's running.
    var nextDeadline: Duration? {
        guard isRunning else { return nil }
        var deadlines = [nextAnnounce, nextRotation, reassembly.nextDeadline].compactMap(\.self)
        if let relay = relays.values.map(\.due).min() {
            deadlines.append(relay)
        }
        if let message = held.map(\.expiry).min() {
            deadlines.append(message)
        }
        let bound = boundPeers
        if let peer = peerTable.records.values
            .filter({ !bound.contains($0.identity.fingerprint) })
            .map({ $0.lastHeard + policy.peerTimeout })
            .min() {
            deadlines.append(peer)
        }
        return deadlines.min()
    }

    /// Does what's due by `now`: changes the peer ID, announces, relays, and forgets what's expired.
    mutating func advance(to now: Moment) {
        guard isRunning else { return }
        let time = now.elapsed
        if let rotation = nextRotation, rotation <= time {
            rotatePeerID(at: now)
        }
        if let announceTime = nextAnnounce, announceTime <= time {
            announce(on: orderedLinkIDs(), at: now)
            nextAnnounce = time + jitteredAnnounceInterval()
        }
        let due = relays.filter { $0.value.due <= time }.sorted { $0.value.due < $1.value.due }
        for (id, relay) in due {
            relays[id] = nil
            sendRelay(relay.packet, from: relay.ingress, at: time)
        }
        if reassembly.removeExpired(at: time) > 0 {
            log.debug("Dropped a message whose fragments stopped coming")
        }
        held.removeAll { $0.expiry <= time }
        retiredPeerIDs = retiredPeerIDs.filter { $0.value > time }
        let bound = boundPeers
        let expired = peerTable.records.values.filter {
            !bound.contains($0.identity.fingerprint) && $0.lastHeard + policy.peerTimeout <= time
        }
        for record in expired {
            peerTable.remove(record.identity.fingerprint, at: time)
            outputs.peersChanged = true
        }
    }

    private mutating func rotatePeerID(at now: Moment) {
        retiredPeerIDs[peerID] = now.elapsed + policy.peerTimeout
        peerID = makePeerID()
        nextRotation = policy.peerIDLifetime.map { now.elapsed + $0 }
        announce(on: orderedLinkIDs(), at: now)
        nextAnnounce = now.elapsed + jitteredAnnounceInterval()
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

    // MARK: Helpers

    /// The identities linked directly to this device.
    private var boundPeers: Set<Fingerprint> {
        Set(links.values.compactMap(\.peer))
    }

    /// How many devices this one is linked to: one for each identity bound to a link, and one for each link not
    /// bound yet.
    private var neighborCount: Int {
        boundPeers.count + links.values.filter { $0.peer == nil }.count
    }

    private func orderedLinkIDs() -> [Mesh.LinkID] {
        links.sorted { $0.value.order < $1.value.order }.map(\.key)
    }

    /// The links a packet goes on: the link to its recipient when it's a neighbour, otherwise one link to each
    /// neighbour but the one it came from. This device's own announces go on every link, so each binds to its peer.
    private func targets(for packet: Packet, excluding ingress: Mesh.LinkID?, at now: Duration) -> [Mesh.LinkID] {
        let ingressPeer = ingress.flatMap { links[$0]?.peer }
        if let recipient = packet.recipient,
           let peer = peerTable.fingerprint(holding: recipient, at: now),
           let direct = orderedLinkIDs().first(where: { links[$0]?.peer == peer }) {
            return direct == ingress || peer == ingressPeer ? [] : [direct]
        }
        let isOwnAnnounce = packet.kind == .announce && packet.sender == peerID
        var reached: Set<Fingerprint> = []
        return orderedLinkIDs().filter { id in
            guard id != ingress else { return false }
            guard let peer = links[id]?.peer else { return true }
            guard peer != ingressPeer else { return false }
            return isOwnAnnounce || reached.insert(peer).inserted
        }
    }

    /// Queues `packet` on each of `targets`, split for each link; returns on how many it was taken.
    @discardableResult
    private mutating func transmit(_ packet: Packet, on targets: [Mesh.LinkID], urgency: LinkQueue.Urgency) -> Int {
        let bytes = packet.encoded()
        var taken = 0
        for link in targets {
            guard let length = links[link]?.maximumDatagramLength,
                  let datagrams = Datagram.split(bytes, maximumLength: length, setID: random.next())
            else { continue }
            guard links[link]?.queue.enqueue(datagrams, urgency: urgency) == true else { continue }
            taken += 1
            if !outputs.readyLinks.contains(link) {
                outputs.readyLinks.append(link)
            }
        }
        return taken
    }

    private mutating func announce(on targets: [Mesh.LinkID], at now: Moment) {
        guard !targets.isEmpty else { return }
        let content = AnnounceContent(identity: identity.publicIdentity, announcement: announcement).encoded()
        do {
            let packet = try makePacket(kind: .announce, recipient: nil, content: content, at: now)
            transmit(packet, on: targets, urgency: .control)
        } catch {
            log.error("Couldn't sign an announce: \(error)")
        }
    }

    private mutating func makePacket(
        kind: Packet.Kind,
        recipient: PeerID?,
        content: Data,
        at now: Moment
    ) throws(MeshError) -> Packet {
        let packet: Packet
        do {
            packet = try Packet.signed(
                kind: kind,
                id: random.next(),
                timestamp: now.timestamp,
                sender: peerID,
                recipient: recipient,
                hopLimit: policy.hopLimit,
                content: content,
                key: identity.signingKey
            )
        } catch {
            throw .signingFailed
        }
        _ = seen.insert(packet.id, at: now.elapsed)
        return packet
    }

    private func isOwn(_ id: PeerID, at now: Moment) -> Bool {
        id == peerID || (retiredPeerIDs[id].map { $0 > now.elapsed } ?? false)
    }

    private func isFresh(_ timestamp: UInt64, at now: Moment) -> Bool {
        let lifetime = policy.packetLifetime.components
        let lifetimeMilliseconds = UInt64(max(0, lifetime.seconds)) * 1000
            + UInt64(max(0, lifetime.attoseconds) / 1_000_000_000_000_000)
        let current = now.timestamp
        let distance = timestamp > current ? timestamp - current : current - timestamp
        return distance <= lifetimeMilliseconds
    }

    private mutating func makePeerID() -> PeerID {
        var id = PeerID(rawValue: random.next())
        while id == peerID || retiredPeerIDs[id] != nil {
            id = PeerID(rawValue: random.next())
        }
        return id
    }

    private mutating func jitteredAnnounceInterval() -> Duration {
        policy.announceInterval * (0.9 + 0.2 * random.nextUnit())
    }
}
