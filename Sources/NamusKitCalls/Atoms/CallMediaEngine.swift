/// The app's audio and video for calls, such as a WebRTC peer connection, which a ``CallCenter`` starts and stops.
///
/// The center calls these methods one at a time, in the order things happened, off the main actor. The engine
/// reports back what its media does through the center: ``CallCenter/reportConnected(_:)`` once the media is
/// through, and ``CallCenter/reportConnectionLost(_:)`` when it drops.
///
/// ```swift
/// struct PeerConnectionEngine: CallMediaEngine {
///     let connections: PeerConnections
///
///     func start(_ call: Call) async throws {
///         try await connections.open(call.id, video: call.hasVideo, muted: call.isMuted)
///     }
///     func stop(_ call: Call) async { await connections.close(call.id) }
///     func setMuted(_ isMuted: Bool, for call: Call) async { await connections.mute(call.id, isMuted) }
///     func setHeld(_ isOnHold: Bool, for call: Call) async { await connections.pause(call.id, isOnHold) }
///     func startAudio() async { await connections.startAudio() }
///     func stopAudio() async { await connections.stopAudio() }
/// }
/// ```
public protocol CallMediaEngine: Sendable {
    /// Starts the call's media: as this device's call starts ringing at the other end, so its offer can go, or as
    /// a call that came in is answered.
    ///
    /// The call says whether it's muted and has video. Audio itself waits for ``startAudio()``.
    ///
    /// - Throws: When the media can't start; the center ends the call as ``CallEndReason/failed``.
    func start(_ call: Call) async throws

    /// Stops the call's media: the call ended, and its state says why.
    func stop(_ call: Call) async

    /// Mutes or unmutes this device's microphone in the call.
    func setMuted(_ isMuted: Bool, for call: Call) async

    /// Holds the call, silent both ways, or resumes it.
    func setHeld(_ isOnHold: Bool, for call: Call) async

    /// Call audio may start.
    ///
    /// With ``CallKitSystem`` the system has activated the app's audio session: start audio input and output,
    /// without activating the session yourself. With ``InAppCallSystem`` it comes as the first call starts or is
    /// answered: activate the session, then start audio.
    func startAudio() async

    /// Call audio stops: the system deactivated the app's audio session, or the last call ended.
    func stopAudio() async
}
