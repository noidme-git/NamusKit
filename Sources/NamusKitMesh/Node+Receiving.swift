import Foundation
import NamusKitCore
import NamusKitIdentity

// Taking datagrams in: reassembly, the checks every packet meets, announces and messages.
extension Node {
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

    mutating func receivePacket(_ bytes: Data, over link: Mesh.LinkID, at now: Moment) {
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
    mutating func receiveAnnounce(_ packet: Packet, over link: Mesh.LinkID, at now: Moment) -> Bool {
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
            content,
            from: packet.sender,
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
    mutating func receiveMessage(_ packet: Packet, at now: Moment) -> Bool {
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

    mutating func deliver(_ packet: Packet, payload: Data, from sender: PublicIdentity) {
        outputs.messages.append(Mesh.Message(
            sender: sender,
            payload: payload,
            isBroadcast: packet.recipient == nil,
            hopCount: Int(packet.hopCount) + 1
        ))
    }

    /// Keeps a message whose sender hasn't announced itself yet, as when the message overtook the announce.
    mutating func hold(_ packet: Packet, payload: Data, at now: Moment) {
        held.append(HeldMessage(packet: packet, payload: payload, expiry: now.elapsed + policy.announceInterval))
        if held.count > Self.maximumHeldMessages {
            held.removeFirst()
        }
    }

    mutating func releaseHeldMessages(from sender: PeerID, at now: Moment) {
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

    func isOwn(_ id: PeerID, at now: Moment) -> Bool {
        id == peerID || (retiredPeerIDs[id].map { $0 > now.elapsed } ?? false)
    }

    func isFresh(_ timestamp: UInt64, at now: Moment) -> Bool {
        let lifetime = policy.packetLifetime.components
        let lifetimeMilliseconds = UInt64(max(0, lifetime.seconds)) * 1000
            + UInt64(max(0, lifetime.attoseconds) / 1_000_000_000_000_000)
        let current = now.timestamp
        let distance = timestamp > current ? timestamp - current : current - timestamp
        return distance <= lifetimeMilliseconds
    }
}
