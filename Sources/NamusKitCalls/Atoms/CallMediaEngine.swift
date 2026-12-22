/// The app's audio and video for calls, such as a WebRTC peer connection, which a ``CallCenter`` starts and stops.
///
/// The center calls these methods one at a time, in the order things happened, off the main actor. It owns each
/// call's media from first to last: the engine hears of a call only through ``prepare(_:)`` or ``start(_:)``, and of
/// its end through ``stop(_:)``, so media never outlives a call the center holds. The engine reports back what its
/// media does through the center: ``CallCenter/reportConnected(_:)`` once the media is through, and
/// ``CallCenter/reportConnectionLost(_:)`` when it drops.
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
    /// Gets the media of a call that rings here ready for what the other side sends before it's answered, such as its
    /// offer: the center calls it as the call comes in, before ``CallCenter/reportIncomingCall(_:)`` returns.
    ///
    /// Nothing may go to the other side yet: ``start(_:)`` comes as the call is answered, and ``stop(_:)`` as it ends,
    /// answered or not.
    func prepare(_ call: Call) async

    /// Starts the call's media: as this device's call starts ringing at the other end, so its offer can go, or as
    /// a call that came in is answered.
    ///
    /// The call says whether it's muted and has video. Audio itself waits for ``startAudio()``.
    ///
    /// - Throws: When the media can't start; the center ends the call as ``CallEndReason/failed``.
    func start(_ call: Call) async throws

    /// Stops the call's media: the call ended, and its state says why. It comes once for every call the engine was
    /// given through ``prepare(_:)`` or ``start(_:)``, whether or not its media started.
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

extension CallMediaEngine {
    /// Does nothing: media that waits for ``start(_:)`` has nothing to get ready while a call rings.
    public func prepare(_ call: Call) async {}
}
