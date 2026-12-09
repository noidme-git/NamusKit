import Foundation
import NamusKitCore
import NamusKitIdentity

// Taking datagrams in: reassembly, link challenges, the checks every packet meets, announces and messages.
extension Node {
    /// Takes a datagram that came over `link`.
    mutating func receive(_ datagram: Data, over link: Mesh.LinkID, at now: Moment) {
        guard isRunning, links[link] != nil else { return }
        switch Datagram(decoding: datagram) {
        case .packet(let bytes):
            receiveFrame(bytes, over: link, at: now)
        case .fragment(let fragment):
            if let bytes = reassembly.add(fragment, over: link, at: now.elapsed) {
                receiveFrame(bytes, over: link, at: now)
            }
        case nil:
            log.debug("Dropped a datagram that doesn't parse")
        }
    }

    /// Takes a whole frame: a challenge or proof for the link, or a packet.
    mutating func receiveFrame(_ bytes: Data, over link: Mesh.LinkID, at now: Moment) {
        switch bytes.first {
        case LinkChallenge.kind:
            answerChallenge(bytes, over: link)
        case LinkProof.kind:
            checkProof(bytes, over: link)
        default:
            receivePacket(bytes, over: link, at: now)
        }
    }

    // MARK: Links

    /// Answers the first challenge that comes over a link with this device's proof.
    mutating func answerChallenge(_ bytes: Data, over link: Mesh.LinkID) {
        guard let challenge = LinkChallenge(decoding: bytes), links[link]?.hasAnsweredChallenge == false else { return }
        links[link]?.hasAnsweredChallenge = true
        do {
            let proof = try LinkProof(answering: challenge, as: identity)
            enqueue(proof.encoded(), on: link, urgency: .control)
        } catch {
            log.error("Couldn't answer a link's challenge: \(error)")
        }
    }

    /// Ties a link to the identity that answered the challenge sent on it.
    mutating func checkProof(_ bytes: Data, over link: Mesh.LinkID) {
        guard let current = links[link], current.peer == nil,
              let proof = LinkProof(decoding: bytes), proof.answers(current.challenge)
        else {
            log.debug("Dropped a link proof that doesn't answer its challenge")
            return
        }
        let peer = proof.identity.fingerprint
        guard peer != fingerprint else { return }
        links[link]?.peer = peer
        outputs.peersChanged = true
    }

    // MARK: Packets

    mutating func receivePacket(_ bytes: Data, over link: Mesh.LinkID, at now: Moment) {
        guard bytes.count <= policy.maximumPacketLength, var packet = Packet(decoding: bytes) else {
            log.debug("Dropped a packet that doesn't parse")
            return
        }
        guard !isOwn(packet.sender, at: now) else { return }
        guard isFresh(packet.timestamp, at: now) else {
            log.debug("Dropped a stale packet from \(redacted: packet.sender)")
            return
        }
        guard !seen.contains(packet.key, at: now.elapsed) else {
            noteCopy(of: packet, over: link, at: now)
            return
        }
        packet.hopLimit = min(packet.hopLimit, policy.hopLimit)
        switch packet.kind {
        case .announce:
            receiveAnnounce(packet, over: link, at: now)
        case .message:
            receiveMessage(packet, over: link, at: now)
        }
    }

    /// Notes that a copy of a packet already taken came over `link`, so a waiting relay leaves that neighbour out, and
    /// is called off when no neighbour is left to send to.
    mutating func noteCopy(of copy: Packet, over link: Mesh.LinkID, at now: Moment) {
        guard var relay = relays[copy.key], relay.packet.body == copy.body else { return }
        relay.skippedLinks.insert(link)
        if let peer = links[link]?.peer {
            relay.skippedPeers.insert(peer)
        }
        if targets(for: relay.packet, skippingLinks: relay.skippedLinks, peers: relay.skippedPeers, at: now.elapsed)
            .isEmpty {
            relays[copy.key] = nil
            log.debug("Called off a relay: every neighbour has the packet")
        } else {
            relays[copy.key] = relay
        }
    }

    /// Takes an announce, and relays it when it's taken.
    mutating func receiveAnnounce(_ packet: Packet, over link: Mesh.LinkID, at now: Moment) {
        guard packet.recipient == nil,
              let content = AnnounceContent(decoding: packet.content),
              content.peerID == packet.sender,
              packet.isSigned(by: content.identity.verifyingKey)
        else {
            log.debug("Dropped an announce that doesn't check")
            return
        }
        let peer = content.identity.fingerprint
        guard peer != fingerprint else { return }
        let outcome = peerTable.accept(
            content,
            timestamp: packet.timestamp,
            route: PeerTable.Route(link: link, hopCount: Int(packet.hopCount) + 1),
            neighborhood: PeerTable.Neighborhood(openLinkCount: links.count, protected: boundPeers),
            at: now.elapsed
        )
        switch outcome {
        case .stale:
            return
        case .refused:
            log.notice("Left out a peer: its link holds its share of the peers known")
            return
        case .added, .changed:
            outputs.peersChanged = true
        case .unchanged:
            break
        }
        // Only an announce taken goes in: one refused or stale is no more than junk, and mustn't push others out.
        seen.insert(packet.key, signedBy: peer, over: link, at: now.elapsed)
        releaseHeldMessages(from: packet.sender, at: now)
        scheduleRelay(of: packet, from: link, at: now)
    }

    /// Takes a message: delivers it and relays it once its signature checks, or holds it until its sender is known.
    mutating func receiveMessage(_ packet: Packet, over link: Mesh.LinkID, at now: Moment) {
        guard let payload = MessageContent.payload(decoding: packet.content),
              payload.count <= policy.maximumMessageLength
        else {
            log.debug("Dropped a message that doesn't parse")
            return
        }
        guard let sender = peerTable.fingerprint(holding: packet.sender, at: now.elapsed),
              let record = peerTable.record(for: sender)
        else {
            hold(packet, payload: payload, from: link, at: now)
            return
        }
        guard packet.isSigned(by: record.identity.verifyingKey) else {
            log.notice("Dropped a message whose signature doesn't match its sender")
            return
        }
        take(packet, payload: payload, from: record.identity, over: link, at: now)
    }

    /// Takes a message whose signature checked: remembers it, delivers it when it's for this device, and relays it
    /// when it's for others too.
    mutating func take(
        _ packet: Packet,
        payload: Data,
        from sender: PublicIdentity,
        over link: Mesh.LinkID,
        at now: Moment
    ) {
        seen.insert(packet.key, signedBy: sender.fingerprint, over: link, at: now.elapsed)
        let isForThisDevice = packet.recipient.map { isOwn($0, at: now) } ?? true
        if isForThisDevice {
            outputs.messages.append(Mesh.Message(
                sender: sender,
                payload: payload,
                isBroadcast: packet.recipient == nil,
                hopCount: Int(packet.hopCount) + 1
            ))
        }
        if packet.recipient == nil || !isForThisDevice {
            scheduleRelay(of: packet, from: link, at: now)
        }
    }

    /// Keeps a message whose sender hasn't announced itself yet, as when the message overtook the announce, for a
    /// peer timeout: long enough for the sender's next announce to come by any route. A copy already held isn't kept
    /// twice; one that differs is, so a forged copy can't push out the real one by coming first.
    mutating func hold(_ packet: Packet, payload: Data, from link: Mesh.LinkID, at now: Moment) {
        guard !held.contains(where: { $0.packet.key == packet.key && $0.packet.body == packet.body }) else { return }
        held.append(HeldMessage(
            packet: packet,
            payload: payload,
            ingress: link,
            expiry: now.elapsed + policy.peerTimeout
        ))
        if held.count > Self.maximumHeldMessages {
            held.removeFirst()
        }
    }

    /// Checks the messages held for `sender` against its announce: takes those whose signature checks, and drops the
    /// rest.
    mutating func releaseHeldMessages(from sender: PeerID, at now: Moment) {
        guard held.contains(where: { $0.packet.sender == sender }),
              let fingerprint = peerTable.fingerprint(holding: sender, at: now.elapsed),
              let record = peerTable.record(for: fingerprint)
        else { return }
        let released = held.filter { $0.packet.sender == sender }
        held.removeAll { $0.packet.sender == sender }
        for message in released where !seen.contains(message.packet.key, at: now.elapsed) {
            guard message.packet.isSigned(by: record.identity.verifyingKey) else {
                log.notice("Dropped a held message whose signature doesn't match its sender")
                continue
            }
            take(message.packet, payload: message.payload, from: record.identity, over: message.ingress, at: now)
        }
    }

    func isOwn(_ id: PeerID, at now: Moment) -> Bool {
        id == peerID || (retiredPeerIDs[id].map { $0 > now.elapsed } ?? false)
    }

    func isFresh(_ timestamp: UInt64, at now: Moment) -> Bool {
        let current = now.timestamp
        let distance = timestamp > current ? timestamp - current : current - timestamp
        return distance <= policy.packetLifetimeMilliseconds
    }
}
