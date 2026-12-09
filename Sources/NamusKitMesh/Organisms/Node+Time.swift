import Foundation
import NamusKitCore
import NamusKitIdentity

// What happens as time passes: announces, peer ID changes, relays coming due, and expiry.
extension Node {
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
            announceOnEveryLink(at: now)
        }
        let due = relays.filter { $0.value.due <= time }.sorted { $0.value.due < $1.value.due }
        for (key, relay) in due {
            relays[key] = nil
            sendRelay(relay, at: time)
        }
        let expiredFragments = reassembly.removeExpired(at: time)
        if expiredFragments > 0 {
            log.debug("Dropped \(expiredFragments) message(s) whose fragments stopped coming")
        }
        let heldCount = held.count
        held.removeAll { $0.expiry <= time }
        if held.count < heldCount {
            log.debug("Dropped \(heldCount - held.count) message(s) whose sender never announced itself")
        }
        retiredPeerIDs = retiredPeerIDs.filter { $0.value > time }
        let bound = boundPeers
        let expired = peerTable.records.values.filter {
            !bound.contains($0.identity.fingerprint) && $0.lastHeard + policy.peerTimeout <= time
        }
        for record in expired {
            peerTable.remove(record.identity.fingerprint, at: time)
            outputs.peersChanged = true
            log.debug("Forgot \(redacted: record.identity.fingerprint.rawRepresentation): not heard from for long")
        }
    }

    mutating func rotatePeerID(at now: Moment) {
        retiredPeerIDs[peerID] = now.elapsed + policy.peerTimeout
        takeNewPeerID()
        log.info("Changed the peer ID, as the policy asks, and announcing the new one")
        nextRotation = policy.peerIDLifetime.map { now.elapsed + $0 }
        announceOnEveryLink(at: now)
    }

    /// Announces on every link, and sets the next announce about an interval from now. It's the announce tick, so it
    /// also reports the frames that failed their checks since the last one.
    mutating func announceOnEveryLink(at now: Moment) {
        announce(on: orderedLinkIDs(), at: now)
        nextAnnounce = now.elapsed + jitteredAnnounceInterval()
        reportRejectedFrames()
    }

    mutating func announce(on targets: [Mesh.LinkID], at now: Moment) {
        guard !targets.isEmpty else { return }
        let content = AnnounceContent(
            identity: identity.publicIdentity,
            nonce: peerIDNonce,
            announcement: announcement
        ).encoded()
        do {
            let packet = try makePacket(kind: .announce, recipient: nil, content: content, at: now)
            let queued = transmit(packet, on: targets, urgency: .control)
            log.debug("Announced on \(queued) of \(targets.count) link(s)")
        } catch {
            log.error("Couldn't sign an announce: \(error)")
        }
    }

    /// Takes a peer ID derived from this device's key and a fresh nonce, unlike the one it holds or those it left.
    mutating func takeNewPeerID() {
        var nonce: Data
        var id: PeerID
        repeat {
            nonce = random.bytes(count: PeerID.nonceLength)
            id = PeerID(verifyingKey: identity.signingKey.verifyingKey, nonce: nonce)
        } while id == peerID || retiredPeerIDs[id] != nil
        peerID = id
        peerIDNonce = nonce
        log.debug("Took the peer ID \(redacted: id)")
    }

    /// Reports, for each link, how many frames failed their checks after the first, which was logged as a warning,
    /// and starts counting again: a device in range that sends junk writes at most two warnings per link for each
    /// announce interval.
    mutating func reportRejectedFrames() {
        for (link, count) in rejectedFrames where count > 1 {
            log.warning("Dropped \(count - 1) more frame(s) from \(redacted: link) that failed their checks")
        }
        rejectedFrames.removeAll()
    }

    mutating func jitteredAnnounceInterval() -> Duration {
        policy.announceInterval * (0.9 + 0.2 * random.nextUnit())
    }
}
