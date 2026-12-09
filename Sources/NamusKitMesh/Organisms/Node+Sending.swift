import Foundation
import NamusKitCore
import NamusKitIdentity

// Sending packets: signing them, the relay chance and delay, which links each packet goes on, and the write queues.
extension Node {
    /// Relays a packet that came over `link` after a random delay, unless the hop limit or the relay chance says not
    /// to.
    mutating func scheduleRelay(of packet: Packet, from link: Mesh.LinkID, at now: Moment) {
        guard packet.hopLimit > 1 else {
            log.debug("Didn't relay a packet: its hop limit ran out")
            return
        }
        if packet.recipient == nil {
            let probability = policy.relayProbability(neighborCount: neighborCount)
            guard probability >= 1 || random.nextUnit() < probability else {
                log.debug("Left a relay to the other \(neighborCount) neighbours, by chance")
                return
            }
        }
        var relayed = packet
        relayed.hopLimit -= 1
        relayed.hopCount = packet.hopCount == .max ? .max : packet.hopCount + 1
        let relay = ScheduledRelay(
            due: now.elapsed + random.duration(in: policy.relayDelay),
            packet: relayed,
            skippedLinks: [link],
            skippedPeers: links[link]?.peer.map { [$0] } ?? []
        )
        guard relay.due > now.elapsed else {
            sendRelay(relay, at: now.elapsed)
            return
        }
        guard relays.count < Self.maximumScheduledRelays else {
            log.warning("Dropped a relay: \(relays.count) wait already")
            return
        }
        relays[packet.key] = relay
        log.debug("Relaying a packet in \(relay.due - now.elapsed)")
    }

    mutating func sendRelay(_ relay: ScheduledRelay, at now: Duration) {
        let destinations = targets(
            for: relay.packet,
            skippingLinks: relay.skippedLinks,
            peers: relay.skippedPeers,
            at: now
        )
        guard !destinations.isEmpty else {
            log.debug("Didn't relay a packet: no neighbour is left to send it to")
            return
        }
        let queued = transmit(relay.packet, on: destinations, urgency: .relayed)
        if queued < destinations.count {
            log.warning("Dropped a relay on \(destinations.count - queued) full link(s)")
        } else {
            log.debug("Relayed a packet on \(queued) link(s)")
        }
    }

    /// The devices linked to this one, as its open links stand.
    var neighborhood: Neighborhood {
        Neighborhood(links: links.mapValues(\.peer))
    }

    /// The identities linked directly to this device.
    var boundPeers: Set<Fingerprint> {
        neighborhood.peers
    }

    /// How many devices this one is linked to: one for each identity bound to a link, and one for each link not
    /// bound yet.
    var neighborCount: Int {
        neighborhood.count
    }

    func orderedLinkIDs() -> [Mesh.LinkID] {
        links.sorted { $0.value.order < $1.value.order }.map(\.key)
    }

    /// The links a packet goes on, leaving out `skippedLinks` and the links to `skippedPeers` and to the peers bound
    /// to `skippedLinks`: the link to its recipient when that's a neighbour, otherwise one link to each neighbour.
    func targets(
        for packet: Packet,
        skippingLinks skippedLinks: Set<Mesh.LinkID>,
        peers skippedPeers: Set<Fingerprint>,
        at now: Duration
    ) -> [Mesh.LinkID] {
        let skipped = skippedPeers.union(skippedLinks.compactMap { links[$0]?.peer })
        let open = orderedLinkIDs().filter { !skippedLinks.contains($0) }
        if let recipient = packet.recipient,
           let peer = peerTable.fingerprint(holding: recipient, at: now),
           boundPeers.contains(peer) {
            guard !skipped.contains(peer) else { return [] }
            return open.first { links[$0]?.peer == peer }.map { [$0] } ?? []
        }
        var reached: Set<Fingerprint> = []
        return open.filter { id in
            guard let peer = links[id]?.peer else { return true }
            return !skipped.contains(peer) && reached.insert(peer).inserted
        }
    }

    /// Queues `packet` on each of `targets`, split for each link; returns on how many it was taken.
    @discardableResult
    mutating func transmit(_ packet: Packet, on targets: [Mesh.LinkID], urgency: LinkQueue.Urgency) -> Int {
        let bytes = packet.encoded()
        var taken = 0
        for link in targets where enqueue(bytes, on: link, urgency: urgency) {
            taken += 1
        }
        return taken
    }

    /// Queues a frame on `link`, split to the link's length; returns whether the link's queue took it.
    @discardableResult
    mutating func enqueue(_ frame: Data, on link: Mesh.LinkID, urgency: LinkQueue.Urgency) -> Bool {
        guard let length = links[link]?.maximumDatagramLength,
              let datagrams = Datagram.split(frame, maximumLength: length, setID: random.next()),
              let outcome = links[link]?.queue.enqueue(datagrams, urgency: urgency)
        else { return false }
        switch outcome {
        case .refused:
            if urgency < .relayed {
                log.warning("The queue on \(redacted: link) has no room: turned away a frame of this device's own")
            }
            return false
        case .queued(let droppedRelays):
            if droppedRelays > 0 {
                log.warning("""
                    Dropped \(droppedRelays) relay(s) waiting on \(redacted: link), to make room for a more urgent \
                    frame
                    """)
            }
        }
        if !outputs.readyLinks.contains(link) {
            outputs.readyLinks.append(link)
        }
        return true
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
            timestamp: nextTimestamp(at: now),
            sender: peerID,
            recipient: recipient,
            hopLimit: policy.hopLimit
        )
        do {
            try packet.sign(content, with: identity.signingKey)
        } catch {
            throw .signingFailed
        }
        seen.insert(packet.key, signedBy: fingerprint, over: nil, at: now.elapsed)
        return packet
    }

    /// The timestamp for the next packet: the device's clock, but never at or behind the last one while that's within
    /// a packet lifetime ahead of the clock.
    ///
    /// Peers order a device's announces by timestamp, so one that went back, as when the clock is corrected after
    /// running ahead, would be taken for an old announce until the clock caught up. A last timestamp further ahead
    /// than a packet lifetime was stale to peers anyway, so the clock takes over at once.
    mutating func nextTimestamp(at now: Moment) -> UInt64 {
        let clock = now.timestamp
        let isClockBehind = lastTimestamp >= clock && lastTimestamp - clock < policy.packetLifetimeMilliseconds
        lastTimestamp = isClockBehind ? lastTimestamp + 1 : clock
        return lastTimestamp
    }
}
