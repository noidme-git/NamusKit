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
/// struct PeerConnectionControls: CallMediaControls {
///     let connections: PeerConnections
///
///     func selectAudioRoute(_ route: AudioRoute) async throws { try await connections.route(to: route) }
///     func setCameraOn(_ isOn: Bool, for call: Call) async throws { try await connections.camera(isOn, call.id) }
///     func switchCamera(to position: CameraPosition) async throws { try await connections.useCamera(position) }
/// }
/// ```
///
/// An app without video, or without calls of more than two, needn't implement the camera methods or
/// ``addParticipant(_:to:)``: their defaults throw ``CallScreenError/notAllowed(_:)``, and a ``CallControlPolicy``
/// that doesn't allow them never offers them.
public protocol CallMediaControls: Sendable {
    /// Sends the call's sound to `route`, one of those the app reported available.
    func selectAudioRoute(_ route: AudioRoute) async throws

    /// Turns this device's camera on or off in `call`.
    func setCameraOn(_ isOn: Bool, for call: Call) async throws

    /// Switches this device's camera to the one at `position`.
    func switchCamera(to position: CameraPosition) async throws

    /// Asks the person with `handle` to join `call`. It returns once they've been asked; the app reports them joining
    /// through ``CallScreenModel/reportParticipant(_:for:in:)``.
    func addParticipant(_ handle: CallHandle, to call: Call) async throws
}

extension CallMediaControls {
    /// Throws ``CallScreenError/notAllowed(_:)`` for the camera: the default for an app without video.
    public func setCameraOn(_ isOn: Bool, for call: Call) async throws {
        throw CallScreenError.notAllowed(.camera)
    }

    /// Throws ``CallScreenError/notAllowed(_:)`` for flipping the camera: the default for an app without video.
    public func switchCamera(to position: CameraPosition) async throws {
        throw CallScreenError.notAllowed(.flipCamera)
    }

    /// Throws ``CallScreenError/notAllowed(_:)`` for adding someone: the default for an app with calls of two.
    public func addParticipant(_ handle: CallHandle, to call: Call) async throws {
        throw CallScreenError.notAllowed(.addParticipant)
    }
}
