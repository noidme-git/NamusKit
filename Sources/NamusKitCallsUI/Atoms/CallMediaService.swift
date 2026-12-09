import NamusKitCalls

/// What a call screen asks of the app's media that a `CallCenter` doesn't do: where the sound goes, the camera, and
/// who else joins a call.
///
/// A `CallCenter` keeps each call's state, mute and hold, and its `CallMediaEngine` starts and stops the media. The
/// screen's other controls are the app's: it implements this protocol over its audio session, its camera and its
/// signalling, and a ``CallScreenModel`` calls it as the person uses the controls. A method that returns has done
/// what was asked; one that throws hasn't, and the model shows the person why.
///
/// ```swift
/// struct PeerConnectionService: CallMediaService {
///     let connections: PeerConnections
///
///     func selectAudioRoute(_ route: AudioRoute) async throws { try await connections.route(to: route) }
///     func setCameraOn(_ isOn: Bool, for call: Call) async throws { try await connections.camera(isOn, call.id) }
///     func selectCamera(_ position: CameraPosition) async throws { try await connections.useCamera(position) }
/// }
/// ```
///
/// The methods may take a while, as a camera does to start. The model waits for each, and keeps what it did only for
/// a call that's still live when it returns: stop the camera with the call's media, in the `CallMediaEngine`, so a
/// camera that finished starting after its call ended doesn't stay on.
///
/// Video and calls of more than two are opt-in, here and in the ``CallControlPolicy``, whose defaults offer neither:
/// an app without them needn't implement the camera methods or ``addParticipant(_:to:)``, whose defaults throw
/// ``CallScreenError/notAllowed(_:)``. An app that turns on `allowsVideo` implements ``setCameraOn(_:for:)`` and
/// ``selectCamera(_:)``; one that raises `maximumOtherParticipants` implements ``addParticipant(_:to:)``.
public protocol CallMediaService: Sendable {
    /// Sends the call's sound to `route`, one of those the app reported available.
    func selectAudioRoute(_ route: AudioRoute) async throws

    /// Turns this device's camera on or off in `call`.
    func setCameraOn(_ isOn: Bool, for call: Call) async throws

    /// Selects the camera at `position` for this device's video.
    func selectCamera(_ position: CameraPosition) async throws

    /// Asks the person with `handle` to join `call`. It returns once they've been asked; the app reports them joining
    /// through ``CallScreenModel/reportParticipant(_:for:in:)``.
    func addParticipant(_ handle: CallHandle, to call: Call) async throws
}

extension CallMediaService {
    /// Throws ``CallScreenError/notAllowed(_:)`` for the camera: the default for an app without video.
    public func setCameraOn(_ isOn: Bool, for call: Call) async throws {
        throw CallScreenError.notAllowed(.camera)
    }

    /// Throws ``CallScreenError/notAllowed(_:)`` for flipping the camera: the default for an app without video.
    public func selectCamera(_ position: CameraPosition) async throws {
        throw CallScreenError.notAllowed(.flipCamera)
    }

    /// Throws ``CallScreenError/notAllowed(_:)`` for adding someone: the default for an app with calls of two.
    public func addParticipant(_ handle: CallHandle, to call: Call) async throws {
        throw CallScreenError.notAllowed(.addParticipant)
    }
}
