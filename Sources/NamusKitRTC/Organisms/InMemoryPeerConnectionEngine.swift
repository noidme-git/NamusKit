import Foundation
import Synchronization

/// A WebRTC engine in memory, for tests, previews and examples: no WebRTC binary, no network, no sound.
///
/// Connections made by one engine find each other: once two of them each have the other's description and one of their
/// own, both connect, select ``selectedPair``, open the data channels either side opened, and deliver what's sent on
/// them. Each connection gathers ``candidates`` as its local description is set, and puts them in it.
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

    /// The candidates each connection gathers as its local description is set.
    public let candidates: [ICECandidate]
    /// The pair connected connections select.
    public let selectedPair: CandidatePair

    private let state = Mutex(State())

    /// Creates an engine.
    ///
    /// - Parameters:
    ///   - candidates: What each connection gathers; one IPv6 and one IPv4 host candidate by default, on documentation
    ///     addresses.
    ///   - selectedPair: The pair connected connections select; a direct IPv6 one by default.
    public init(
        candidates: [ICECandidate]? = nil,
        selectedPair: CandidatePair = CandidatePair(local: .host, remote: .host, addressFamily: .ipv6)
    ) {
        self.candidates = candidates ?? Self.documentationCandidates
        self.selectedPair = selectedPair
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
            let connection = InMemoryPeerConnection(number: state.connections.count + 1, configuration: configuration, engine: self)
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
              peer.remotePeerNumber == connection.number, connection.hasBothDescriptions, peer.hasBothDescriptions else {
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
        "candidate:2 1 udp 2122194687 192.0.2.10 50001 typ host generation 0 network-id 2",
    ].compactMap { try? ICECandidate(line: $0) }
}

/// A peer connection in memory, made by an ``InMemoryPeerConnectionEngine``: it records what it's asked, and connects to
/// the engine's other connection whose descriptions it has.
public final class InMemoryPeerConnection: PeerConnection {
    private struct State {
        var tracks: Set<MediaKind> = []
        var sending: [MediaKind: Bool] = [:]
        var version = 0
        var localDescription: SessionDescription?
        var remoteDescription: SessionDescription?
        var remoteCandidates: [ICECandidate] = []
        var audioEncoding: AudioEncoding?
        var videoEncoding: VideoEncoding?
        var channels: [String] = []
        var openChannels: Set<String> = []
        var peer: InMemoryPeerConnection?
        var sent: [(Data, String)] = []
        var statistics: [StatisticsEntry]?
        var offers: [Bool] = []
        var isClosed = false
    }

    /// The connection's number among the engine's, carried in its descriptions.
    public let number: Int
    /// What the connection was made with.
    public let configuration: PeerConnectionConfiguration
    /// What the connection reports.
    public let events: AsyncStream<PeerConnectionEvent>

    private let continuation: AsyncStream<PeerConnectionEvent>.Continuation
    private let state = Mutex(State())
    private weak let engine: InMemoryPeerConnectionEngine?

    init(number: Int, configuration: PeerConnectionConfiguration, engine: InMemoryPeerConnectionEngine) {
        self.number = number
        self.configuration = configuration
        self.engine = engine
        (events, continuation) = AsyncStream.makeStream()
        if configuration.candidatePoolSize > 0 {
            continuation.yield(.gatheringStateChanged(.gathering))
        }
    }

    // MARK: What a test reads and does

    /// The tracks added, by kind.
    public var tracks: Set<MediaKind> {
        state.withLock { $0.tracks }
    }

    /// Whether the track of `kind` sends; nil when there's none.
    public func isSending(_ kind: MediaKind) -> Bool? {
        state.withLock { $0.tracks.contains(kind) ? $0.sending[kind, default: true] : nil }
    }

    /// The offers made, each true when it restarted ICE.
    public var offers: [Bool] {
        state.withLock { $0.offers }
    }

    /// The other side's description, as set.
    public var remoteDescription: SessionDescription? {
        state.withLock { $0.remoteDescription }
    }

    /// The candidates added from the other side, in order.
    public var remoteCandidates: [ICECandidate] {
        state.withLock { $0.remoteCandidates }
    }

    /// The audio sender's encoding, as last set.
    public var audioEncoding: AudioEncoding? {
        state.withLock { $0.audioEncoding }
    }

    /// The video sender's encoding, as last set.
    public var videoEncoding: VideoEncoding? {
        state.withLock { $0.videoEncoding }
    }

    /// The data channels opened here, by label.
    public var dataChannels: [String] {
        state.withLock { $0.channels }
    }

    /// Whether the connection is closed.
    public var isClosed: Bool {
        state.withLock { $0.isClosed }
    }

    /// The statistics ``statistics()`` returns: by default, once connected, a report of the selected pair.
    public func setStatistics(_ entries: [StatisticsEntry]) {
        state.withLock { $0.statistics = entries }
    }

    /// Reports `event`, as the engine would.
    public func emit(_ event: PeerConnectionEvent) {
        continuation.yield(event)
    }

    // MARK: PeerConnection

    /// Adds a track.
    public func addTrack(_ kind: MediaKind) async throws(RTCError) {
        try check(.addTrack)
        state.withLock { _ = $0.tracks.insert(kind) }
    }

    /// Removes a track.
    public func removeTrack(_ kind: MediaKind) async {
        state.withLock { state in
            state.tracks.remove(kind)
            state.sending[kind] = nil
        }
    }

    /// Starts or stops sending a track.
    public func setSending(_ kind: MediaKind, isEnabled: Bool) async {
        state.withLock { state in
            if state.tracks.contains(kind) {
                state.sending[kind] = isEnabled
            }
        }
    }

    /// Makes an offer with an audio section, and a video one when there's a video track.
    public func makeOffer(restartsICE: Bool) async throws(RTCError) -> SessionDescription {
        try check(.makeOffer)
        return state.withLock { state in
            state.offers.append(restartsICE)
            state.version += 1
            return SessionDescription(kind: .offer, sdp: Self.sdp(number: number, version: state.version, video: state.tracks.contains(.video)))
        }
    }

    /// Makes an answer to the remote offer.
    public func makeAnswer() async throws(RTCError) -> SessionDescription {
        try check(.makeAnswer)
        return try state.withLock { state throws(RTCError) in
            guard state.remoteDescription?.kind == .offer else { throw .invalidDescription }
            state.version += 1
            return SessionDescription(kind: .answer, sdp: Self.sdp(number: number, version: state.version, video: state.tracks.contains(.video)))
        }
    }

    /// Sets the local description and gathers the engine's candidates for it.
    public func setLocalDescription(_ description: SessionDescription) async throws(RTCError) {
        try check(.setLocalDescription)
        guard description.sdp.hasPrefix("v=") else { throw .invalidDescription }
        let candidates = engine?.candidates ?? []
        state.withLock { state in
            let lines = candidates.map { "a=" + $0.line }
            var sdp = SDPLines(description.sdp)
            if let audio = sdp.section("audio") {
                sdp.lines.insert(contentsOf: lines, at: audio.upperBound)
            }
            state.localDescription = SessionDescription(kind: description.kind, sdp: sdp.text)
        }
        continuation.yield(.gatheringStateChanged(.gathering))
        for candidate in candidates {
            continuation.yield(.candidateGathered(candidate))
        }
        continuation.yield(.gatheringStateChanged(.complete))
        engine?.connectIfReady(self)
    }

    /// Sets the other side's description.
    public func setRemoteDescription(_ description: SessionDescription) async throws(RTCError) {
        try check(.setRemoteDescription)
        guard description.sdp.hasPrefix("v=") else { throw .invalidDescription }
        state.withLock { $0.remoteDescription = description }
        engine?.connectIfReady(self)
    }

    /// The local description, with the engine's candidates.
    public func localDescription() async -> SessionDescription? {
        state.withLock { $0.localDescription }
    }

    /// Adds a remote candidate; fails before the remote description is set, as WebRTC does.
    public func addRemoteCandidate(_ candidate: ICECandidate) async throws(RTCError) {
        try check(.addRemoteCandidate)
        try state.withLock { state throws(RTCError) in
            guard state.remoteDescription != nil else { throw .engineFailed(code: -1) }
            state.remoteCandidates.append(candidate)
        }
    }

    /// Sets the audio sender's encoding.
    public func setAudioEncoding(_ encoding: AudioEncoding) async throws(RTCError) {
        try check(.setEncoding)
        state.withLock { $0.audioEncoding = encoding }
    }

    /// Sets the video sender's encoding.
    public func setVideoEncoding(_ encoding: VideoEncoding) async throws(RTCError) {
        try check(.setEncoding)
        state.withLock { $0.videoEncoding = encoding }
    }

    /// Opens a data channel, which opens on both sides once they're connected.
    public func openDataChannel(_ configuration: DataChannelConfiguration) async throws(RTCError) {
        try check(.openDataChannel)
        let peer = state.withLock { state in
            state.channels.append(configuration.label)
            return state.peer
        }
        if let peer {
            openChannel(configuration.label)
            peer.openChannel(configuration.label)
        }
    }

    /// Sends data to the linked connection.
    public func send(_ data: Data, on label: String) async throws(RTCError) {
        try check(.send)
        let peer = try state.withLock { state throws(RTCError) in
            guard state.openChannels.contains(label) else { throw .dataChannelNotOpen }
            state.sent.append((data, label))
            return state.peer
        }
        peer?.emit(.dataReceived(data, label: label))
    }

    /// The statistics set, or a report of the selected pair once connected.
    public func statistics() async throws(RTCError) -> [StatisticsEntry] {
        try check(.statistics)
        let (entries, isLinked) = state.withLock { ($0.statistics, $0.peer != nil) }
        if let entries {
            return entries
        }
        guard isLinked, let pair = engine?.selectedPair else { return [] }
        return Self.report(for: pair)
    }

    /// Closes the connection and finishes its events.
    public func close() async {
        let wasOpen = state.withLock { state in
            defer { state.isClosed = true }
            return !state.isClosed
        }
        guard wasOpen else { return }
        continuation.yield(.connectionStateChanged(.closed))
        continuation.finish()
    }

    // MARK: Linking

    /// The engine number of the connection the remote description came from.
    var remotePeerNumber: Int? {
        state.withLock { state in
            state.remoteDescription.flatMap { Self.number(in: $0.sdp) }
        }
    }

    var hasBothDescriptions: Bool {
        state.withLock { $0.localDescription != nil && $0.remoteDescription != nil && !$0.isClosed }
    }

    func link(to peer: InMemoryPeerConnection, pair: CandidatePair) {
        let channels = state.withLock { state in
            state.peer = peer
            return state.channels
        }
        continuation.yield(.connectionStateChanged(.connecting))
        continuation.yield(.pairSelected(pair))
        continuation.yield(.connectionStateChanged(.connected))
        for label in channels {
            openChannel(label)
            peer.openChannel(label)
        }
    }

    func openChannel(_ label: String) {
        let isNew = state.withLock { $0.openChannels.insert(label).inserted }
        if isNew {
            continuation.yield(.dataChannelChanged(label: label, isOpen: true))
        }
    }

    private func check(_ operation: InMemoryPeerConnectionEngine.Operation) throws(RTCError) {
        guard !state.withLock({ $0.isClosed }) else { throw .connectionClosed }
        try engine?.takeFailure(operation)
    }

    /// A description of a call's media: Opus behind redundant audio, as WebRTC offers them, and VP8 for video.
    static func sdp(number: Int, version: Int, video: Bool) -> String {
        var lines = [
            "v=0",
            "o=- \(number) \(version) IN IP4 127.0.0.1",
            "s=-",
            "t=0 0",
            "a=group:BUNDLE 0\(video ? " 1" : "")",
            "m=audio 9 UDP/TLS/RTP/SAVPF 63 111",
            "c=IN IP4 0.0.0.0",
            "a=mid:0",
            "a=rtpmap:63 red/48000/2",
            "a=fmtp:63 111/111",
            "a=rtpmap:111 opus/48000/2",
            "a=fmtp:111 minptime=10;useinbandfec=1",
        ]
        if video {
            lines += [
                "m=video 9 UDP/TLS/RTP/SAVPF 96",
                "c=IN IP4 0.0.0.0",
                "a=mid:1",
                "a=rtpmap:96 VP8/90000",
            ]
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    /// The connection number in a description's origin line.
    static func number(in sdp: String) -> Int? {
        let origin = SDPLines(sdp).lines.first { $0.hasPrefix("o=") }
        return origin.flatMap { line in line.split(separator: " ").dropFirst().first.flatMap { Int($0) } }
    }

    /// A report whose transport selected `pair`, with a 40 ms round trip.
    static func report(for pair: CandidatePair) -> [StatisticsEntry] {
        let address = pair.addressFamily == .ipv4 ? "192.0.2.10" : "2001:db8::1"
        return [
            StatisticsEntry(id: "T01", type: "transport", strings: ["selectedCandidatePairId": "CP1"]),
            StatisticsEntry(
                id: "CP1",
                type: "candidate-pair",
                strings: ["state": "succeeded", "localCandidateId": "L1", "remoteCandidateId": "R1"],
                numbers: ["currentRoundTripTime": 0.04, "availableOutgoingBitrate": 1_000_000, "nominated": 1]
            ),
            StatisticsEntry(id: "L1", type: "local-candidate", strings: ["candidateType": pair.local.logName, "address": address]),
            StatisticsEntry(id: "R1", type: "remote-candidate", strings: ["candidateType": pair.remote.logName, "address": address]),
        ]
    }
}
