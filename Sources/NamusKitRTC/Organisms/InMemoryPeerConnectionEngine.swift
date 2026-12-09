import Foundation
import Synchronization

/// A WebRTC engine in memory, for tests, previews and examples: no WebRTC binary, no network, no sound.
///
/// Connections made by one engine find each other: once two of them each have the other's description and one of their
/// own, both connect, select ``selectedPair``, open the data channels either side opened, and deliver what's sent on
/// them. Each connection gathers ``candidates`` as its local description is set, and puts them in it unless
/// ``describesCandidates`` is off, as an engine whose description lags its gathering would. Each description names its
/// ICE generation's username fragment, a new one with each ICE restart, this side's or the other's; a restarted
/// generation gathers the same candidates on new ports, as WebRTC's new sockets do.
///
/// A test can also drive a connection by hand: ``InMemoryPeerConnection/emit(_:)`` reports any event, and
/// ``failNext(_:with:)`` makes an operation fail once. Neither the engine nor its connections log.
///
/// ```swift
/// let engine = InMemoryPeerConnectionEngine()
/// let caller = PeerSession(engine: engine, role: .caller)
/// let callee = PeerSession(engine: engine, role: .callee(.contact))
/// ```
public final class InMemoryPeerConnectionEngine: PeerConnectionEngine {
    /// An operation a test can make fail.
    public enum Operation: Sendable, Hashable {
        /// ``makePeerConnection(_:)``.
        case makePeerConnection
        /// ``PeerConnection/addTrack(_:)``.
        case addTrack
        /// ``PeerConnection/makeOffer(restartsICE:)``.
        case makeOffer
        /// ``PeerConnection/makeAnswer()``.
        case makeAnswer
        /// ``PeerConnection/setLocalDescription(_:)``.
        case setLocalDescription
        /// ``PeerConnection/setRemoteDescription(_:)``.
        case setRemoteDescription
        /// ``PeerConnection/addRemoteCandidate(_:)``.
        case addRemoteCandidate
        /// ``PeerConnection/setAudioEncoding(_:)`` and ``PeerConnection/setVideoEncoding(_:)``.
        case setEncoding
        /// ``PeerConnection/openDataChannel(_:)``.
        case openDataChannel
        /// ``PeerConnection/send(_:on:)``.
        case send
        /// ``PeerConnection/statistics()``.
        case statistics
    }

    private struct State {
        var connections: [InMemoryPeerConnection] = []
        var linked: Set<Int> = []
        var failures: [Operation: RTCError] = [:]
        var isAudioEnabled = false
    }

    /// The candidates each connection gathers as its local description is set, on these ports in its first ICE
    /// generation.
    public let candidates: [ICECandidate]
    /// The pair connected connections select.
    public let selectedPair: CandidatePair
    /// Whether a connection's local description carries the candidates it gathered.
    public let describesCandidates: Bool

    private let state = Mutex(State())

    /// Creates an engine.
    ///
    /// - Parameters:
    ///   - candidates: What each connection gathers; one IPv6 and one IPv4 host candidate by default, on documentation
    ///     addresses.
    ///   - selectedPair: The pair connected connections select; a direct IPv6 one by default.
    ///   - describesCandidates: Whether a local description carries the candidates gathered for it; on by default.
    public init(
        candidates: [ICECandidate]? = nil,
        selectedPair: CandidatePair = CandidatePair(local: .host, remote: .host, addressFamily: .ipv6),
        describesCandidates: Bool = true
    ) {
        self.candidates = candidates ?? Self.documentationCandidates
        self.selectedPair = selectedPair
        self.describesCandidates = describesCandidates
    }

    /// The connections made, oldest first.
    public var connections: [InMemoryPeerConnection] {
        state.withLock { $0.connections }
    }

    /// Whether the audio unit is on.
    public var isAudioEnabled: Bool {
        state.withLock { $0.isAudioEnabled }
    }

    /// Makes the next `operation`, on the engine or any of its connections, fail with `error`.
    public func failNext(_ operation: Operation, with error: RTCError) {
        state.withLock { $0.failures[operation] = error }
    }

    /// Makes a connection.
    public func makePeerConnection(
        _ configuration: PeerConnectionConfiguration
    ) async throws(RTCError) -> any PeerConnection {
        try takeFailure(.makePeerConnection)
        return state.withLock { state in
            let connection = InMemoryPeerConnection(
                number: state.connections.count + 1,
                configuration: configuration,
                engine: self
            )
            state.connections.append(connection)
            return connection
        }
    }

    /// Turns the audio unit on or off.
    public func setAudioEnabled(_ isEnabled: Bool) async {
        state.withLock { $0.isAudioEnabled = isEnabled }
    }

    /// Throws the failure set for `operation`, once.
    func takeFailure(_ operation: Operation) throws(RTCError) {
        if let error = state.withLock({ $0.failures.removeValue(forKey: operation) }) {
            throw error
        }
    }

    /// The connection whose descriptions carry `number`.
    func connection(_ number: Int) -> InMemoryPeerConnection? {
        state.withLock { $0.connections.first { $0.number == number } }
    }

    /// Connects `connection` and its peer once both have both descriptions, once.
    func connectIfReady(_ connection: InMemoryPeerConnection) {
        guard let peerNumber = connection.remotePeerNumber, let peer = self.connection(peerNumber),
              peer.remotePeerNumber == connection.number,
              connection.hasBothDescriptions, peer.hasBothDescriptions else {
            return
        }
        let isNew = state.withLock { state in
            let key = min(connection.number, peer.number) * 1_000_000 + max(connection.number, peer.number)
            return state.linked.insert(key).inserted
        }
        guard isNew else { return }
        connection.link(to: peer, pair: selectedPair)
        peer.link(to: connection, pair: selectedPair)
    }

    /// One IPv6 and one IPv4 host candidate, on addresses kept for documentation.
    static let documentationCandidates: [ICECandidate] = [
        "candidate:1 1 udp 2122262783 2001:db8::1 50000 typ host generation 0 network-id 1",
        "candidate:2 1 udp 2122194687 192.0.2.10 50001 typ host generation 0 network-id 2"
    ].compactMap { try? ICECandidate(line: $0) }
}
