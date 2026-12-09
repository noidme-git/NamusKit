import Foundation
import NamusKitIdentity
@testable import NamusKitMesh

/// The date every test clock and simulation starts at: a whole number of seconds, so dates worked out from it are
/// exact.
let testStartDate = Date(timeIntervalSince1970: 1_800_000_000)

extension Mesh.Policy {
    /// The standard policy, but with relays at once, for tests that await results rather than move a clock.
    static var immediateRelays: Mesh.Policy {
        var policy = Mesh.Policy.standard
        policy.relayDelay = .zero ... .zero
        return policy
    }
}

extension Data {
    /// `count` bytes that differ from one position to the next, so a misplaced fragment shows.
    static func pattern(count: Int) -> Data {
        Data((0 ..< count).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ 7) })
    }
}

extension Mesh.LinkID {
    /// A new random link ID.
    static func random() -> Mesh.LinkID {
        Mesh.LinkID(UUID())
    }
}

/// A datagram carrying `packet` with `content`, signed by `identity` whatever peer ID the packet claims, as a
/// forger's would be.
func signedDatagram(_ packet: Packet, content: Data, by identity: Identity) throws -> Data {
    var packet = packet
    try packet.sign(content, with: identity.signingKey)
    return Datagram.packet(packet.encoded()).encoded()
}

/// A device that isn't a node: it signs its own announces and broadcasts, as many of them as a test likes.
struct ScriptedSender {
    let identity: Identity
    let nonce: Data
    private(set) var nextID: UInt64 = 1

    /// A sender with a new identity, under the peer ID derived from `nonceByte`.
    init(identity: Identity = Identity(), nonceByte: UInt8 = 7) {
        self.identity = identity
        nonce = Data(repeating: nonceByte, count: PeerID.nonceLength)
    }

    var peerID: PeerID {
        PeerID(verifyingKey: identity.publicIdentity.verifyingKey, nonce: nonce)
    }

    /// Its announce, as it would come `hopCount` hops from it.
    mutating func announce(hopCount: UInt8 = 0, timestamp: UInt64) throws -> Data {
        defer { nextID += 1 }
        var packet = makePacket(.announce, timestamp: timestamp)
        packet.hopCount = hopCount
        let content = AnnounceContent(identity: identity.publicIdentity, nonce: nonce, announcement: Data())
        return try signedDatagram(packet, content: content.encoded(), by: identity)
    }

    private func makePacket(_ kind: Packet.Kind, timestamp: UInt64) -> Packet {
        Packet(kind: kind, id: nextID, timestamp: timestamp, sender: peerID, recipient: nil, hopLimit: 7)
    }

    /// A broadcast of `payload`.
    mutating func broadcast(_ payload: Data, timestamp: UInt64) throws -> Data {
        defer { nextID += 1 }
        let packet = makePacket(.message, timestamp: timestamp)
        return try signedDatagram(packet, content: MessageContent.encoded(payload), by: identity)
    }
}
