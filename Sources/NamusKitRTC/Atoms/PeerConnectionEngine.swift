import Foundation

/// A WebRTC implementation: the seam between the kit and the WebRTC binary the app chooses.
///
/// The kit has no WebRTC code of its own. An app links a WebRTC build, such as a public prebuilt framework or its own
/// patched one, and adapts it to this protocol and ``PeerConnection``: a few dozen lines that map the kit's values onto
/// the framework's types. Tests and previews use ``InMemoryPeerConnectionEngine``.
///
/// ```swift
/// struct FrameworkEngine: PeerConnectionEngine {
///     let factory: RTCPeerConnectionFactory
///
///     func makePeerConnection(
///         _ configuration: PeerConnectionConfiguration
///     ) async throws(RTCError) -> any PeerConnection {
///         try FrameworkPeerConnection(factory: factory, configuration: configuration)
///     }
///     func setAudioEnabled(_ isEnabled: Bool) async {
///         RTCAudioSession.sharedInstance().isAudioEnabled = isEnabled
///     }
/// }
/// ```
public protocol PeerConnectionEngine: Sendable {
    /// Makes a peer connection. It may start gathering at once, when the configuration's candidate pool asks for it.
    ///
    /// - Throws: ``RTCError/engineFailed(code:)`` when the engine can't make one.
    func makePeerConnection(_ configuration: PeerConnectionConfiguration) async throws(RTCError) -> any PeerConnection

    /// Starts or stops the engine's audio unit, the microphone and playback every connection shares. With manual
    /// audio, it waits for this once the audio session is active.
    func setAudioEnabled(_ isEnabled: Bool) async
}

/// One WebRTC peer connection, as an engine adapts it.
///
/// The negotiation methods (``makeOffer(restartsICE:)``, ``makeAnswer()``, ``setLocalDescription(_:)`` and
/// ``setRemoteDescription(_:)``) are called one at a time, in order, never two at once. Every other method may be
/// called while one of them is suspended, such as a remote candidate added or a track muted while a description is
/// being set, so an adapter keeps its state safe across them, as WebRTC does on its signalling thread. Media tracks
/// are named by their kind and data channels by their label: a call has one audio track, one video track at most, and
/// a few channels.
public protocol PeerConnection: Sendable {
    /// What the connection reports, from when it's made until it closes; one consumer reads it.
    var events: AsyncStream<PeerConnectionEvent> { get }

    /// Adds a track that sends `kind` from this device: the microphone, or the camera.
    func addTrack(_ kind: TrackKind) async throws(RTCError)
    /// Removes the track that sends `kind`. Does nothing when there's none.
    func removeTrack(_ kind: TrackKind) async
    /// Starts or stops sending the track of `kind`, keeping it: muting, or pausing video.
    func setSending(_ kind: TrackKind, isEnabled: Bool) async

    /// Makes an offer.
    ///
    /// - Parameter restartsICE: Whether the offer restarts ICE: new credentials, new candidates, new pairs.
    func makeOffer(restartsICE: Bool) async throws(RTCError) -> SessionDescription
    /// Makes an answer to the offer set as the remote description.
    func makeAnswer() async throws(RTCError) -> SessionDescription
    /// Sets this side's description, which starts gathering for it.
    func setLocalDescription(_ description: SessionDescription) async throws(RTCError)
    /// Sets the other side's description.
    func setRemoteDescription(_ description: SessionDescription) async throws(RTCError)
    /// This side's description as it stands, with the candidates gathered for it so far; nil before one is set.
    func localDescription() async -> SessionDescription?
    /// Adds a candidate from the other side. The remote description is set already.
    func addRemoteCandidate(_ candidate: ICECandidate) async throws(RTCError)

    /// Sets how the audio sender encodes the voice.
    func setAudioEncoding(_ encoding: AudioEncoding) async throws(RTCError)
    /// Sets how the video sender encodes the picture.
    func setVideoEncoding(_ encoding: VideoEncoding) async throws(RTCError)

    /// Opens a data channel. The other side's opens as the connection connects.
    func openDataChannel(_ configuration: DataChannelConfiguration) async throws(RTCError)
    /// Sends `data` on the open channel with `label`.
    ///
    /// - Throws: ``RTCError/dataChannelNotOpen`` when no channel with that label is open.
    func send(_ data: Data, on label: String) async throws(RTCError)

    /// The connection's statistics now.
    func statistics() async throws(RTCError) -> [StatisticsEntry]

    /// Closes the connection, its tracks and channels, and finishes ``events``.
    func close() async
}
