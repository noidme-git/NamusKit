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
            reject("Dropped a datagram that doesn't parse, from \(redacted: link)", from: link)
        }
    }

    /// Logs a frame from `link` that failed its checks, without letting a device in range fill the log: the first
    /// since the last report is a warning, and the rest are debug lines, counted for the report the next announce
    /// brings (see ``reportRejectedFrames()``).
    mutating func reject(_ message: @autoclosure () -> LogMessage, from link: Mesh.LinkID) {
        let count = rejectedFrames[link, default: 0] + 1
        rejectedFrames[link] = count
        log.write(message(), at: count == 1 ? .warning : .debug)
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
        guard let current = links[link] else {
            log.debug("Ignored a challenge on \(redacted: link), which isn't open")
            return
        }
        guard let challenge = LinkChallenge(decoding: bytes) else {
            reject("Dropped a challenge that doesn't parse, from \(redacted: link)", from: link)
            return
        }
        guard !current.hasAnsweredChallenge else {
            log.debug("Ignored a challenge on \(redacted: link): it's answered already")
            return
        }
        links[link]?.hasAnsweredChallenge = true
        do {
            let proof = try LinkProof(answering: challenge, as: identity)
            enqueue(proof.encoded(), on: link, urgency: .control)
            log.debug("Answered the challenge on \(redacted: link)")
        } catch {
            log.error("Couldn't answer a link's challenge: \(error)")
        }
    }

    /// Ties a link to the identity that answered the challenge sent on it.
    mutating func checkProof(_ bytes: Data, over link: Mesh.LinkID) {
        guard let current = links[link] else {
            log.debug("Ignored a link proof on \(redacted: link), which isn't open")
            return
        }
        guard current.peer == nil else {
            log.debug("Ignored a link proof on \(redacted: link): the link has proved where it leads already")
            return
        }
        guard let proof = LinkProof(decoding: bytes) else {
            reject("Dropped a link proof that doesn't parse, from \(redacted: link)", from: link)
            return
        }
        guard proof.answers(current.challenge) else {
            reject("Dropped a link proof on \(redacted: link) that doesn't answer its challenge", from: link)
            return
        }
        let peer = proof.identity.fingerprint
        guard peer != fingerprint else {
            log.debug("\(redacted: link) leads back to this device")
            return
        }
        links[link]?.peer = peer
        outputs.peersChanged = true
        log.debug("\(redacted: link) proved it leads to \(redacted: peer.rawRepresentation)")
    }

    // MARK: Packets

    mutating func receivePacket(_ bytes: Data, over link: Mesh.LinkID, at now: Moment) {
        guard bytes.count <= policy.maximumPacketLength, var packet = Packet(decoding: bytes) else {
            reject("Dropped a packet that doesn't parse, from \(redacted: link)", from: link)
            return
        }
        guard !isOwn(packet.sender, at: now) else {
            log.debug("Dropped a copy of this device's own packet")
            return
        }
        guard isFresh(packet.timestamp, at: now) else {
            log.debug("Dropped a stale packet from \(redacted: packet.sender)")
            return
        }
        guard !seen.contains(packet.key, at: now.elapsed) else {
            log.debug("Dropped a copy of a packet already taken")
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
            reject("Dropped an announce that doesn't check, from \(redacted: link)", from: link)
            return
        }
        let peer = content.identity.fingerprint
        guard peer != fingerprint else {
            log.debug("Dropped this device's own announce, under an earlier peer ID")
            return
        }
        let outcome = peerTable.accept(
            content,
            timestamp: packet.timestamp,
            route: PeerTable.Route(link: link, hopCount: Int(packet.hopCount) + 1),
            neighborhood: neighborhood,
            at: now.elapsed
        )
        let token = peer.rawRepresentation
        switch outcome {
        case .stale:
            log.debug("Dropped an announce from \(redacted: token) older than the last one taken")
            return
        case .refused:
            log.notice("Left out a peer: its neighbour holds its share of the peers known")
            return
        case .added:
            outputs.peersChanged = true
            log.debug("Found \(redacted: token), \(Int(packet.hopCount) + 1) hop(s) away")
        case .changed:
            outputs.peersChanged = true
            log.debug("\(redacted: token) announced a change")
        case .unchanged:
            log.debug("\(redacted: token) announced itself again")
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
            reject("Dropped a message that doesn't parse, from \(redacted: link)", from: link)
            return
        }
        guard let sender = peerTable.fingerprint(holding: packet.sender, at: now.elapsed),
              let record = peerTable.record(for: sender)
        else {
            hold(packet, payload: payload, from: link, at: now)
            return
        }
        guard packet.isSigned(by: record.identity.verifyingKey) else {
            reject(
                "Dropped a message whose signature doesn't match \(redacted: sender.rawRepresentation)",
                from: link
            )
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
            log.debug("""
                Received a \(public: packet.recipient == nil ? "broadcast" : "message") from \
                \(redacted: sender.fingerprint.rawRepresentation), \(Int(packet.hopCount) + 1) hop(s) away
                """)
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
        guard !held.contains(where: { $0.packet.key == packet.key && $0.packet.body == packet.body }) else {
            log.debug("Dropped a copy of a message held already")
            return
        }
        held.append(HeldMessage(
            packet: packet,
            payload: payload,
            ingress: link,
            expiry: now.elapsed + policy.peerTimeout
        ))
        log.debug("Holding a message until its sender announces itself: \(held.count) held")
        if held.count > Self.maximumHeldMessages {
            held.removeFirst()
            log.warning("Dropped the oldest held message: more than \(Self.maximumHeldMessages) were held")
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
                reject(
                    "Dropped a held message whose signature doesn't match \(redacted: fingerprint.rawRepresentation)",
                    from: message.ingress
                )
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
