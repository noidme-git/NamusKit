import Foundation
import NamusKitCore
import NamusKitIdentity

// Sending packets: signing them, the relay chance and delay, which links each packet goes on, and the write queues.
extension Node {
    mutating func scheduleRelay(of packet: Packet, from link: Mesh.LinkID, at now: Moment) {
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

    mutating func sendRelay(_ packet: Packet, from ingress: Mesh.LinkID, at now: Duration) {
        let destinations = targets(for: packet, excluding: ingress, at: now)
        guard !destinations.isEmpty else { return }
        if transmit(packet, on: destinations, urgency: .relayed) < destinations.count {
            log.debug("Dropped a relay on a full link")
        }
    }

    /// The identities linked directly to this device.
    var boundPeers: Set<Fingerprint> {
        Set(links.values.compactMap(\.peer))
    }

    /// How many devices this one is linked to: one for each identity bound to a link, and one for each link not
    /// bound yet.
    var neighborCount: Int {
        boundPeers.count + links.values.filter { $0.peer == nil }.count
    }

    func orderedLinkIDs() -> [Mesh.LinkID] {
        links.sorted { $0.value.order < $1.value.order }.map(\.key)
    }

    /// The links a packet goes on: the link to its recipient when it's a neighbour, otherwise one link to each
    /// neighbour but the one it came from. This device's own announces go on every link, so each binds to its peer.
    func targets(for packet: Packet, excluding ingress: Mesh.LinkID?, at now: Duration) -> [Mesh.LinkID] {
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
    mutating func transmit(_ packet: Packet, on targets: [Mesh.LinkID], urgency: LinkQueue.Urgency) -> Int {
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

    /// Makes a packet from this device under its current peer ID, signs it, and notes it as seen, so its copies
    /// coming back are dropped.
    mutating func makePacket(
        kind: Packet.Kind,
        recipient: PeerID?,
        content: Data,
        at now: Moment
    ) throws(MeshError) -> Packet {
        var packet = Packet(
            kind: kind,
            id: random.next(),
            timestamp: now.timestamp,
            sender: peerID,
            recipient: recipient,
            hopLimit: policy.hopLimit
        )
        do {
            try packet.sign(content, with: identity.signingKey)
        } catch {
            throw .signingFailed
        }
        _ = seen.insert(packet.id, at: now.elapsed)
        return packet
    }
}
