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
            announce(on: orderedLinkIDs(), at: now)
            nextAnnounce = time + jitteredAnnounceInterval()
        }
        let due = relays.filter { $0.value.due <= time }.sorted { $0.value.due < $1.value.due }
        for (key, relay) in due {
            relays[key] = nil
            sendRelay(relay, at: time)
        }
        if reassembly.removeExpired(at: time) > 0 {
            log.debug("Dropped a message whose fragments stopped coming")
        }
        let heldCount = held.count
        held.removeAll { $0.expiry <= time }
        if held.count < heldCount {
            log.debug("Dropped messages whose sender never announced itself")
        }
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

    mutating func rotatePeerID(at now: Moment) {
        retiredPeerIDs[peerID] = now.elapsed + policy.peerTimeout
        takeNewPeerID()
        nextRotation = policy.peerIDLifetime.map { now.elapsed + $0 }
        announce(on: orderedLinkIDs(), at: now)
        nextAnnounce = now.elapsed + jitteredAnnounceInterval()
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
            transmit(packet, on: targets, urgency: .control)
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
    }

    mutating func jitteredAnnounceInterval() -> Duration {
        policy.announceInterval * (0.9 + 0.2 * random.nextUnit())
    }
}
