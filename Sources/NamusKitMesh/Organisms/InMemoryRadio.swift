import Foundation

/// Simulated airwaves for several ``InMemoryRadio``s in one process, so tests can run a mesh of many devices without
/// Bluetooth.
///
/// Radios are in range of each other only when the test says so, with ``connect(_:_:)``. A link opens on both sides
/// once both radios are started and available, and datagrams sent on it arrive at the other end at once, whole and in
/// order.
///
/// ```swift
/// let airspace = InMemoryAirspace()
/// let (a, b, c) = (await airspace.makeRadio(), await airspace.makeRadio(), await airspace.makeRadio())
/// await airspace.connect(a, b)
/// await airspace.connect(b, c) // a reaches c only through b
/// let meshA = Mesh(radio: a, identity: Identity())
/// ```
public actor InMemoryAirspace {
    private struct RadioState {
        var maximumDatagramLength: Int
        var availability = Mesh.Availability.available
        var continuation: AsyncStream<Mesh.RadioEvent>.Continuation?
        var isUsable: Bool {
            continuation != nil && availability == .available
        }
    }

    private struct Pair: Hashable {
        let first: UUID
        let second: UUID

        init(_ one: UUID, _ other: UUID) {
            (first, second) = one.uuidString < other.uuidString ? (one, other) : (other, one)
        }
    }

    /// The two ends of a connection: each radio's own ID for the link.
    private struct Connection {
        var links: [UUID: Mesh.LinkID]
        var isOpen = false
    }

    private var radios: [UUID: RadioState] = [:]
    private var connections: [Pair: Connection] = [:]
    private var datagramCount = 0

    /// Creates empty airwaves.
    public init() {}

    /// Makes a radio in these airwaves, in range of nothing yet.
    ///
    /// - Parameter maximumDatagramLength: The longest datagram its links carry. A link between two radios carries the
    ///   shorter of their two lengths, as Bluetooth agrees on the smaller one.
    public func makeRadio(maximumDatagramLength: Int = 512) -> InMemoryRadio {
        let radio = InMemoryRadio(airspace: self)
        radios[radio.id] = RadioState(maximumDatagramLength: maximumDatagramLength)
        return radio
    }

    /// Puts two radios in range of each other, opening a link between them once both are started and available.
    public func connect(_ radio: InMemoryRadio, _ other: InMemoryRadio) {
        precondition(radio.id != other.id, "A radio can't connect to itself.")
        let pair = Pair(radio.id, other.id)
        guard connections[pair] == nil else { return }
        connections[pair] = Connection(links: [radio.id: Mesh.LinkID(UUID()), other.id: Mesh.LinkID(UUID())])
        openIfUsable(pair)
    }

    /// Takes two radios out of range of each other, closing the link between them.
    public func disconnect(_ radio: InMemoryRadio, _ other: InMemoryRadio) {
        let pair = Pair(radio.id, other.id)
        close(pair)
        connections[pair] = nil
    }

    /// Changes whether a radio can be used, as when the person switches Bluetooth off. Its links close while it isn't
    /// available, and open again when it is.
    public func setAvailability(_ availability: Mesh.Availability, of radio: InMemoryRadio) {
        guard radios[radio.id] != nil else { return }
        radios[radio.id]?.availability = availability
        radios[radio.id]?.continuation?.yield(.availabilityChanged(availability))
        for pair in connections.keys where pair.first == radio.id || pair.second == radio.id {
            if availability == .available {
                openIfUsable(pair)
            } else {
                close(pair)
            }
        }
    }

    /// How many datagrams have been carried, for tests that count what a mesh sends.
    public var deliveredDatagramCount: Int {
        datagramCount
    }

    // MARK: For radios

    func start(_ id: UUID) -> AsyncStream<Mesh.RadioEvent> {
        stop(id)
        let (stream, continuation) = AsyncStream.makeStream(of: Mesh.RadioEvent.self)
        radios[id]?.continuation = continuation
        continuation.yield(.availabilityChanged(radios[id]?.availability ?? .unknown))
        for pair in connections.keys where pair.first == id || pair.second == id {
            openIfUsable(pair)
        }
        return stream
    }

    func stop(_ id: UUID) {
        guard radios[id]?.continuation != nil else { return }
        for pair in connections.keys where pair.first == id || pair.second == id {
            close(pair)
        }
        radios[id]?.continuation?.finish()
        radios[id]?.continuation = nil
    }

    func send(_ datagram: Data, over link: Mesh.LinkID, from id: UUID) throws(MeshError) {
        guard let (pair, connection) = connections.first(where: { $0.value.links[id] == link }),
              connection.isOpen
        else { throw .linkClosed }
        let otherID = pair.first == id ? pair.second : pair.first
        precondition(
            datagram.count <= maximumDatagramLength(of: pair),
            "A mesh sent a datagram longer than its link carries."
        )
        guard let otherLink = connection.links[otherID] else { throw .linkClosed }
        datagramCount += 1
        radios[otherID]?.continuation?.yield(.received(datagram, over: otherLink))
    }

    func disconnect(_ link: Mesh.LinkID, from id: UUID) {
        guard let pair = connections.first(where: { $0.value.links[id] == link })?.key else { return }
        close(pair)
        connections[pair] = nil
    }

    // MARK: Links

    private func openIfUsable(_ pair: Pair) {
        guard var connection = connections[pair], !connection.isOpen,
              radios[pair.first]?.isUsable == true, radios[pair.second]?.isUsable == true
        else { return }
        connection.isOpen = true
        connections[pair] = connection
        let length = maximumDatagramLength(of: pair)
        for id in [pair.first, pair.second] {
            if let link = connection.links[id] {
                radios[id]?.continuation?.yield(.linkOpened(link, maximumDatagramLength: length))
            }
        }
    }

    private func close(_ pair: Pair) {
        guard var connection = connections[pair], connection.isOpen else { return }
        connection.isOpen = false
        connections[pair] = connection
        for id in [pair.first, pair.second] {
            if let link = connection.links[id] {
                radios[id]?.continuation?.yield(.linkClosed(link))
            }
        }
    }

    private func maximumDatagramLength(of pair: Pair) -> Int {
        min(radios[pair.first]?.maximumDatagramLength ?? 0, radios[pair.second]?.maximumDatagramLength ?? 0)
    }
}

/// A radio that lives in an ``InMemoryAirspace``, for tests.
///
/// Make one with ``InMemoryAirspace/makeRadio(maximumDatagramLength:)``, and put it in range of others with
/// ``InMemoryAirspace/connect(_:_:)``.
public final class InMemoryRadio: Mesh.Radio {
    /// Identifies the radio in its airspace.
    let id = UUID()
    private let airspace: InMemoryAirspace

    init(airspace: InMemoryAirspace) {
        self.airspace = airspace
    }

    /// Starts the radio: links open to the started radios it's connected to.
    public func start() async -> AsyncStream<Mesh.RadioEvent> {
        await airspace.start(id)
    }

    /// Stops the radio, closing its links.
    public func stop() async {
        await airspace.stop(id)
    }

    /// Delivers a datagram to the other end of `link` at once.
    ///
    /// - Throws: ``MeshError/linkClosed`` when the link isn't open.
    public func send(_ datagram: Data, over link: Mesh.LinkID) async throws(MeshError) {
        try await airspace.send(datagram, over: link, from: id)
    }

    /// Closes `link`, as if the other device moved out of range; the radios stay out of range until connected again.
    public func disconnect(_ link: Mesh.LinkID) async {
        await airspace.disconnect(link, from: id)
    }
}
