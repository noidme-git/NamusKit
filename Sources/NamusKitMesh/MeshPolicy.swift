import Foundation

extension Mesh {
    /// How a mesh announces itself, relays, and bounds what it holds.
    ///
    /// The standard policy suits phones in a room or a street: messages reach up to 7 hops, each device announces
    /// itself every 15 seconds and changes its peer ID every 15 minutes, and a message is at most 32 KiB.
    ///
    /// ```swift
    /// var policy = Mesh.Policy.standard
    /// policy.maximumHops = 4 // A crowded venue: keep floods local.
    /// let mesh = Mesh(radio: radio, identity: identity, policy: policy)
    /// ```
    public struct Policy: Sendable, Hashable {
        /// The most hops a packet travels: 1 reaches only devices in range, 7 (the standard) reaches devices up to six
        /// relays away. Values are kept between 1 and 255.
        ///
        /// A packet that arrives asking for more hops is held to this.
        public var maximumHops: Int

        /// How often the mesh announces this device to every peer it can reach, so they know it's still there.
        ///
        /// Each announce goes a little earlier or later, at random by up to a tenth of the interval, so devices that
        /// started together don't announce together. A device also announces itself at once to each new link.
        public var announceInterval: Duration

        /// How long a peer that isn't linked directly stays known after its last announce.
        ///
        /// Keep it several ``announceInterval``s long, so one or two lost announces don't make a peer drop out. A
        /// peer linked directly stays while its link is open; one whose last link closes leaves at once, and comes
        /// back with its next announce if other devices still reach it.
        public var peerTimeout: Duration

        /// How long this device keeps a peer ID before it takes a new random one; nil keeps one per ``Mesh/start()``.
        ///
        /// The peer ID is the short address in every packet's header. Changing it keeps an observer from linking
        /// packets sent far apart in time by their header alone. It doesn't hide the device: announces carry its
        /// public identity, which doesn't change. Packets sent to the old ID are still taken for a ``peerTimeout``.
        public var peerIDLifetime: Duration?

        /// How far a packet's timestamp may be from this device's clock, either way, before the packet is dropped.
        ///
        /// It bounds how long packets are remembered to drop their copies: a copy that comes later than this is
        /// dropped as stale. Allow for devices whose clocks are a little apart.
        public var packetLifetime: Duration

        /// How long a relay waits, at random within this range, before it sends a packet on.
        ///
        /// The wait spreads relays out, and lets a device that hears a copy from a neighbour first skip its own relay
        /// when it has more than two neighbours. A range of zero relays at once.
        public var relayDelay: ClosedRange<Duration>

        /// The lowest chance, from 0 to 1, that a device relays a broadcast it receives.
        ///
        /// A device with up to three neighbours relays every broadcast, so a chain of devices never breaks. With more,
        /// each relays with a chance of 2 / (neighbours - 1), never below this: the denser the mesh, the more copies
        /// each device hears, and the fewer it needs to send. Packets sent to one peer are always relayed.
        public var minimumRelayProbability: Double

        /// How long a message split into fragments may wait for its next fragment before what has arrived is
        /// dropped.
        public var fragmentTimeout: Duration

        /// The longest message payload the mesh sends or accepts, in bytes.
        ///
        /// A message longer than a link's datagrams is split into fragments, and each device on the way holds the
        /// fragments until the whole message has arrived. This bounds that memory.
        public var maximumMessageLength: Int

        /// How many bytes may wait to be written on one link before the mesh drops the least urgent.
        ///
        /// Announces go first, then this device's own messages, then the packets it relays. When a link's queue is
        /// full, relayed packets that haven't started are dropped to make room for more urgent ones; a send that
        /// still doesn't fit is refused.
        public var linkQueueCapacity: Int

        /// Creates a policy; each value defaults to the standard one.
        public init(
            maximumHops: Int = 7,
            announceInterval: Duration = .seconds(15),
            peerTimeout: Duration = .seconds(60),
            peerIDLifetime: Duration? = .seconds(15 * 60),
            packetLifetime: Duration = .seconds(120),
            relayDelay: ClosedRange<Duration> = .milliseconds(10) ... .milliseconds(150),
            minimumRelayProbability: Double = 0.5,
            fragmentTimeout: Duration = .seconds(30),
            maximumMessageLength: Int = 32 * 1024,
            linkQueueCapacity: Int = 512 * 1024
        ) {
            self.maximumHops = maximumHops
            self.announceInterval = announceInterval
            self.peerTimeout = peerTimeout
            self.peerIDLifetime = peerIDLifetime
            self.packetLifetime = packetLifetime
            self.relayDelay = relayDelay
            self.minimumRelayProbability = minimumRelayProbability
            self.fragmentTimeout = fragmentTimeout
            self.maximumMessageLength = maximumMessageLength
            self.linkQueueCapacity = linkQueueCapacity
        }

        /// The standard policy.
        public static let standard = Policy()

        /// The hop limit packets start with and are held to.
        var hopLimit: UInt8 {
            UInt8(clamping: max(1, maximumHops))
        }

        /// The chance of relaying a broadcast with `neighborCount` neighbours.
        func relayProbability(neighborCount: Int) -> Double {
            guard neighborCount > 3 else { return 1 }
            let floor = min(1, max(0, minimumRelayProbability))
            return max(floor, 2 / Double(neighborCount - 1))
        }

        /// The longest packet the mesh reassembles: the longest payload and its header and signature, or the longest
        /// announce.
        var maximumPacketLength: Int {
            let longestAnnounce = Mesh.maximumAnnouncementLength + Packet.publicIdentityLength
            return max(maximumMessageLength, longestAnnounce) + Packet.maximumOverhead
        }
    }
}
