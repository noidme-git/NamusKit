import Foundation

/// A call system with no call screen of its own: calls show only in the app's screens.
///
/// Use it where CallKit isn't, such as on the Mac, and in previews. It takes every report and request at once,
/// and stands in for the system's audio session: it says ``CallSystemAction/activateAudio`` as the first call
/// starts or is answered, and ``CallSystemAction/deactivateAudio`` once the last one ends, so the media engine
/// starts and stops audio as it would with CallKit, activating the session itself.
@MainActor
public final class InAppCallSystem: CallSystem {
    /// Where the system hands what it performs; the ``CallCenter`` sets it.
    public var actionHandler: (@MainActor (CallSystemAction) -> Bool)?

    /// The calls under way, started or answered, that audio is on for.
    private var audioCalls: Set<UUID> = []

    /// Creates a call system with no call screen.
    public init() {}

    /// Takes a call that came in; it rings in the app's own screens.
    public func reportIncomingCall(_ call: Call, completion: @escaping @MainActor (Result<Void, CallError>) -> Void) {
        completion(.success(()))
    }

    /// Does nothing but call `completion`: without a call screen, there's no call to report.
    public func reportDiscardedCall(completion: @escaping @MainActor () -> Void) {
        completion()
    }

    /// Does nothing: the app's screens show the call connecting.
    public func reportConnecting(_ id: UUID) {}

    /// Does nothing: the app's screens show the call's time.
    public func reportConnected(_ id: UUID, at date: Date) {}

    /// Stops audio when it was the last call under way.
    public func reportEnded(_ id: UUID, reason: CallEndReason, at date: Date) {
        stopAudio(for: id)
    }

    /// Does nothing: the app's screens show the call as it is.
    public func reportUpdated(_ call: Call) {}

    /// Starts the call, and audio with it when it's the first call under way.
    public func requestStart(_ call: Call) async throws(CallError) {
        startAudio(for: call.id)
    }

    /// Answers the call, and starts audio when it's the first call under way.
    public func requestAnswer(_ id: UUID) async throws(CallError) {
        startAudio(for: id)
    }

    /// Ends the call, and stops audio when it was the last call under way.
    public func requestEnd(_ id: UUID) async throws(CallError) {
        stopAudio(for: id)
    }

    /// Does nothing: the call center holds the call's media.
    public func requestHold(_ isOnHold: Bool, for id: UUID) async throws(CallError) {}

    /// Does nothing: the call center mutes the call's media.
    public func requestMute(_ isMuted: Bool, for id: UUID) async throws(CallError) {}

    private func startAudio(for id: UUID) {
        let wasSilent = audioCalls.isEmpty
        audioCalls.insert(id)
        if wasSilent {
            _ = actionHandler?(.activateAudio)
        }
    }

    private func stopAudio(for id: UUID) {
        guard audioCalls.remove(id) != nil, audioCalls.isEmpty else { return }
        _ = actionHandler?(.deactivateAudio)
    }
}
