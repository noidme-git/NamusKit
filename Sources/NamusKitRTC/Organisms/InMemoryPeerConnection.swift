import Foundation
import Synchronization

/// A peer connection in memory, made by an ``InMemoryPeerConnectionEngine``: it records what it's asked, and connects
/// to the engine's other connection whose descriptions it has.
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
            let sdp = Self.sdp(number: number, version: state.version, video: state.tracks.contains(.video))
            return SessionDescription(kind: .offer, sdp: sdp)
        }
    }

    /// Makes an answer to the remote offer.
    public func makeAnswer() async throws(RTCError) -> SessionDescription {
        try check(.makeAnswer)
        return try state.withLock { state throws(RTCError) in
            guard state.remoteDescription?.kind == .offer else { throw .invalidDescription }
            state.version += 1
            let sdp = Self.sdp(number: number, version: state.version, video: state.tracks.contains(.video))
            return SessionDescription(kind: .answer, sdp: sdp)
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
}
