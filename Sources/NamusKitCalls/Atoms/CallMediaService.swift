/// What a person does with a call's media that a ``CallCenter`` doesn't: where the sound plays, the camera, and who
/// else joins a call.
///
/// A ``CallCenter`` keeps each call's state, mute and hold, and its ``CallMediaEngine`` starts and stops the media. A
/// call screen's other controls go to this protocol: NamusKitCallsRTC's `PeerCallMedia` implements it over WebRTC, or
/// the app does over its own audio session, camera and signalling. A method that returns has done what was asked; one
/// that throws hasn't.
///
/// ```swift
/// struct GroupCallMedia: CallMediaService {
///     let media: PeerCallMedia
///     let invitations: Invitations
///
///     func audioOutputs() async -> AsyncStream<AudioOutputs> { await media.audioOutputs() }
///     func selectAudioOutput(_ output: AudioOutput) async throws { try await media.selectAudioOutput(output) }
///     func setCameraOn(_ isOn: Bool, for call: Call) async throws { try await media.setCameraOn(isOn, for: call) }
///     func addParticipant(_ handle: CallHandle, to call: Call) async throws {
///         try await invitations.invite(handle, to: call.id)
///     }
/// }
/// ```
///
/// The methods may take a while, as a camera does to start: stop the camera with the call's media, in the
/// ``CallMediaEngine``, so a camera that finished starting after its call ended doesn't stay on.
///
/// Video and calls of more than two are opt-in: an app without them needn't implement the camera methods or
/// ``addParticipant(_:to:)``, whose defaults throw ``CallError/unsupported``.
public protocol CallMediaService: Sendable {
    /// Where the call's sound plays and where else it can go: now, then after each change, such as when headphones
    /// are plugged in or the person moves the sound, until the task reading the stream is cancelled.
    func audioOutputs() async -> AsyncStream<AudioOutputs>

    /// Sends the call's sound to `output`, one of those reported available.
    func selectAudioOutput(_ output: AudioOutput) async throws

    /// Turns this device's camera on or off in `call`.
    func setCameraOn(_ isOn: Bool, for call: Call) async throws

    /// Selects the camera at `position` for this device's video.
    func selectCamera(_ position: CameraPosition) async throws

    /// Asks the person with `handle` to join `call`. It returns once they've been asked; the app hears of them joining
    /// over its signalling.
    func addParticipant(_ handle: CallHandle, to call: Call) async throws
}

extension CallMediaService {
    /// Throws ``CallError/unsupported``: the default for an app without video.
    public func setCameraOn(_ isOn: Bool, for call: Call) async throws {
        throw CallError.unsupported
    }

    /// Throws ``CallError/unsupported``: the default for an app without video.
    public func selectCamera(_ position: CameraPosition) async throws {
        throw CallError.unsupported
    }

    /// Throws ``CallError/unsupported``: the default for an app with calls of two.
    public func addParticipant(_ handle: CallHandle, to call: Call) async throws {
        throw CallError.unsupported
    }
}
