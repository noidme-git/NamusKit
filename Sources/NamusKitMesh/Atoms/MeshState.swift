import Foundation
import NamusKitIdentity

extension Mesh {
    /// A device the mesh reaches: who it is, what it announced, and how far away it is.
    public struct Peer: Sendable, Hashable, Identifiable {
        /// The peer's public identity, proved by the signature on its announce.
        public let identity: PublicIdentity

        /// What the peer's app announced about it, such as a display name or what it can do; empty when it announced
        /// nothing. The mesh doesn't read it.
        public let announcement: Data

        /// How many hops away the peer is: 1 for a device linked directly, 2 for one a single relay away, and so on.
        public let hopCount: Int

        /// Creates a peer.
        public init(identity: PublicIdentity, announcement: Data, hopCount: Int) {
            self.identity = identity
            self.announcement = announcement
            self.hopCount = hopCount
        }

        /// The fingerprint of the peer's identity, which stays the same while its peer ID changes.
        public var id: Fingerprint {
            identity.fingerprint
        }

        /// Whether the peer is linked directly to this device.
        public var isNeighbor: Bool {
            hopCount == 1
        }
    }

    /// A message that arrived through the mesh, from a peer whose signature on it was checked.
    ///
    /// The mesh doesn't encrypt payloads: relays can read them. Seal a private payload to its recipient before
    /// sending it, such as with NamusKitIdentity's `Identity.seal(_:to:)`.
    public struct Message: Sendable, Hashable {
        /// Who sent it. The packet's signature proves it.
        public let sender: PublicIdentity

        /// What the sender's app sent.
        public let payload: Data

        /// Whether it was broadcast to every peer, rather than sent to this device alone.
        public let isBroadcast: Bool

        /// How many hops it travelled: 1 when the sender is linked directly to this device.
        public let hopCount: Int

        /// Creates a message.
        public init(sender: PublicIdentity, payload: Data, isBroadcast: Bool, hopCount: Int) {
            self.sender = sender
            self.payload = payload
            self.isBroadcast = isBroadcast
            self.hopCount = hopCount
        }
    }

    /// What a mesh is doing: whether its radio can be used, whether it's running, and which peers it reaches.
    public struct State: Sendable, Hashable {
        /// Whether the radio can be used.
        public var availability: Availability

        /// Whether the mesh has been started and not stopped.
        public var isRunning: Bool

        /// The peers the mesh reaches, ordered by fingerprint.
        public var peers: [Peer]

        /// Creates a state.
        public init(availability: Availability, isRunning: Bool, peers: [Peer]) {
            self.availability = availability
            self.isRunning = isRunning
            self.peers = peers
        }

        /// Whether the mesh is looking for nearby devices: it's running and its radio is available.
        public var isScanning: Bool {
            isRunning && availability == .available
        }

        /// The peers linked directly to this device.
        public var neighbors: [Peer] {
            peers.filter(\.isNeighbor)
        }
    }
}
