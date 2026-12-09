import Foundation

extension Mesh {
    /// A short-range radio that finds nearby devices running the same mesh and carries datagrams to them.
    ///
    /// A radio is the mesh's link layer. It finds other devices, keeps a link open to each it can reach, and carries
    /// datagrams of at most each link's ``RadioEvent/linkOpened(_:maximumDatagramLength:)`` length, in order, without
    /// joining or splitting them. Everything above that (peers, announces, fragments and relaying) is the mesh's.
    ///
    /// ``BluetoothRadio`` is the radio for devices; ``InMemoryRadio`` simulates several devices in one process for
    /// tests. Implement this protocol to run the mesh over another link layer.
    public protocol Radio: Sendable {
        /// Starts finding nearby devices and accepting their links, and returns what happens from then on.
        ///
        /// The stream starts with the radio's ``Availability`` and ends when ``stop()`` is called. A second call
        /// without a stop in between ends the first stream and returns a new one.
        func start() async -> AsyncStream<RadioEvent>

        /// Stops finding devices, closes every link, and ends the stream ``start()`` returned.
        func stop() async

        /// Sends one datagram over `link`, waiting while the radio's own buffer for it is full.
        ///
        /// The mesh sends on a link one datagram at a time, never longer than the link's maximum length. Returning
        /// means the radio has taken the datagram, not that it arrived.
        ///
        /// - Throws: ``MeshError/linkClosed`` when the link isn't open, or closes while the send waits.
        func send(_ datagram: Data, over link: LinkID) async throws(MeshError)

        /// Closes `link`, if the radio can. Its ``RadioEvent/linkClosed(_:)`` follows.
        func disconnect(_ link: LinkID) async
    }

    /// Something that happened on a ``Radio``.
    public enum RadioEvent: Sendable, Hashable {
        /// The radio can now be used, or can't any more.
        case availabilityChanged(Availability)

        /// A link to a nearby device opened. Every datagram sent on it must be at most `maximumDatagramLength` bytes.
        case linkOpened(LinkID, maximumDatagramLength: Int)

        /// A link closed. A radio doesn't use its ID for another link.
        case linkClosed(LinkID)

        /// A datagram arrived over a link.
        case received(Data, over: LinkID)
    }

    /// Whether a radio can be used.
    public enum Availability: Sendable, Hashable {
        /// Not known yet, such as while the system starts the radio.
        case unknown
        /// The radio is switched off, or resetting.
        case poweredOff
        /// The person hasn't allowed the app to use the radio, or a restriction doesn't.
        case unauthorized
        /// The device has no radio of this kind, or none that can take both roles.
        case unsupported
        /// The radio is on and allowed.
        case available
    }

    /// One link between this device and a nearby one, as its radio names it.
    ///
    /// Two devices can be joined by more than one link, such as one in each direction over Bluetooth. Each has its own
    /// ID and opens and closes on its own; the mesh sends over one of them.
    public struct LinkID: Sendable, Hashable, CustomStringConvertible {
        /// The radio's identifier for the link.
        public let rawValue: UUID

        /// Wraps a radio's identifier for a link.
        public init(_ rawValue: UUID) {
            self.rawValue = rawValue
        }

        /// The identifier as text.
        public var description: String {
            rawValue.uuidString
        }
    }
}
