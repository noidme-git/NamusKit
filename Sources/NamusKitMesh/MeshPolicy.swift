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

        /// How often the mesh announces this device to every peer it can reach, so they know it's still there. At least
        /// one second.
        ///
        /// Each announce goes a little earlier or later, at random by up to a tenth of the interval, so devices that
        /// started together don't announce together. A device also announces itself at once to each new link.
        public var announceInterval: Duration

        /// How long a peer stays known after its last announce while no link leads straight to it. Never shorter than
        /// ``announceInterval``.
        ///
        /// Keep it several ``announceInterval``s long, so one or two lost announces don't make a peer drop out. A
        /// peer linked directly stays while its link is open. When its last link closes it stays this long too, as
        /// other devices may still reach it, unless its next announce comes and keeps it.
        public var peerTimeout: Duration

        /// How long this device keeps a peer ID before it takes a new one; nil keeps one per ``Mesh/start()``. At least
        /// one second.
        ///
        /// The peer ID is the short address in every packet's header. Changing it keeps an observer from linking
        /// packets sent far apart in time by their header alone. It doesn't hide the device: announces carry its
        /// public identity, which doesn't change. Packets sent to the old ID are still taken for a ``peerTimeout``.
        public var peerIDLifetime: Duration?

        /// How far a packet's timestamp may be from this device's clock, either way, before the packet is dropped. At
        /// least one second.
        ///
        /// It bounds how long packets are remembered to drop their copies: a copy that comes later than this is
        /// dropped as stale. Allow for devices whose clocks are a little apart.
        public var packetLifetime: Duration

        /// How long a relay waits, at random within this range, before it sends a packet on. Negative bounds count as
        /// zero.
        ///
        /// The wait spreads relays out, and lets a device leave out the neighbours it hears a copy from first: when
        /// every neighbour it would send to has sent it a copy, it skips its relay. A range of zero relays at once.
        public var relayDelay: ClosedRange<Duration>

        /// The lowest chance, from 0 to 1, that a device relays a broadcast it receives.
        ///
        /// A device with up to three neighbours relays every broadcast, so a chain of devices never breaks. With more,
        /// each relays with a chance of 2 / (neighbours - 1), never below this: the denser the mesh, the more copies
        /// each device hears, and the fewer it needs to send. Packets sent to one peer are always relayed.
        public var minimumRelayProbability: Double

        /// How long a message split into fragments may wait for its next fragment before what has arrived is
        /// dropped. At least one second.
        public var fragmentTimeout: Duration

        /// The longest message payload the mesh sends or accepts, in bytes. Negative counts as zero.
        ///
        /// A message longer than a link's datagrams is split into fragments, and each device on the way holds the
        /// fragments until the whole message has arrived. This bounds that memory.
        public var maximumMessageLength: Int

        /// How many bytes may wait to be written on one link before the mesh drops the least urgent. At least 512,
        /// the longest Bluetooth datagram.
        ///
        /// Announces go first, then this device's own messages, then the packets it relays. When a link's queue is
        /// full, relayed packets that haven't started are dropped to make room for more urgent ones; a send that
        /// still doesn't fit is refused.
        public var linkQueueCapacity: Int

        /// The most peers the mesh keeps track of at once. At least 1.
        ///
        /// Identities cost nothing to make, so this bounds what one device announcing many of them can make the mesh
        /// hold, and the room is shared fairly among the neighbours announces come through. A neighbour is an identity
        /// proved on a link, and a link that proves none counts as one of its own. So a device linked twice, once in
        /// each Bluetooth role, that proves one identity on both links is one neighbour with one share, and any device
        /// has at most one share for each link it opens, however many identities it makes. When it's full, a new peer
        /// is left out when its neighbour already holds its share, this number divided by the neighbours; otherwise it
        /// takes the place of the peer heard longest ago through the neighbour holding the most, so a neighbour's
        /// peers make room for another's only while it holds at least as many. Peers linked directly always stay.
        ///
        /// A peer left out is as good as unknown: the mesh can't check the signatures on its messages, so it neither
        /// delivers nor relays them, and it can't send to it.
        public var maximumPeers: Int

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
            linkQueueCapacity: Int = 512 * 1024,
            maximumPeers: Int = 256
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
            self.maximumPeers = maximumPeers
        }

        /// The standard policy.
        public static let standard = Policy()

        /// This policy with every value inside the bounds its documentation states, as the mesh uses it.
        func bounded() -> Policy {
            var policy = self
            let second = Duration.seconds(1)
            policy.announceInterval = max(second, announceInterval)
            policy.peerTimeout = max(policy.announceInterval, peerTimeout)
            policy.peerIDLifetime = peerIDLifetime.map { max(second, $0) }
            policy.packetLifetime = max(second, packetLifetime)
            let lowestDelay = max(.zero, relayDelay.lowerBound)
            policy.relayDelay = lowestDelay ... max(lowestDelay, relayDelay.upperBound)
            policy.minimumRelayProbability = min(1, max(0, minimumRelayProbability))
            policy.fragmentTimeout = max(second, fragmentTimeout)
            policy.maximumMessageLength = max(0, maximumMessageLength)
            policy.linkQueueCapacity = max(512, linkQueueCapacity)
            policy.maximumPeers = max(1, maximumPeers)
            return policy
        }

        /// ``packetLifetime`` in whole milliseconds, as packet timestamps count.
        var packetLifetimeMilliseconds: UInt64 {
            let components = packetLifetime.components
            return UInt64(max(0, components.seconds)) * 1000
                + UInt64(max(0, components.attoseconds) / 1_000_000_000_000_000)
        }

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
            max(maximumMessageLength, AnnounceContent.maximumLength) + Packet.maximumOverhead
        }
    }
}
