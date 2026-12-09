import Foundation
import NamusKitCore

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
    private let log: Log

    /// Creates a call system with no call screen.
    ///
    /// - Parameter log: Where it writes what it's told and when it turns audio on and off, under "calls.in-app",
    ///   with call identifiers redacted.
    public init(log: Log = .disabled) {
        var log = log
        log.category = "calls.in-app"
        self.log = log
    }

    /// Takes a call that came in; it rings in the app's own screens.
    public func reportIncomingCall(_ call: Call, completion: @escaping @MainActor (Result<Void, CallError>) -> Void) {
        log.debug("Call \(redacted: call.id) rings in the app's own screens")
        completion(.success(()))
    }

    /// Does nothing but call `completion`: without a call screen, there's no call to report.
    public func reportDiscardedCall(completion: @escaping @MainActor () -> Void) {
        log.debug("A call that ends at once: without a call screen, there's nothing to report")
        completion()
    }

    /// Does nothing: the app's screens show the call connecting.
    public func reportConnecting(_ id: UUID) {}

    /// Does nothing: the app's screens show the call's time.
    public func reportConnected(_ id: UUID, at date: Date) {}

    /// Stops audio when it was the last call under way.
    public func reportEnded(_ id: UUID, reason: CallEndReason, at date: Date) {
        log.debug("Call \(redacted: id) ended elsewhere: \(public: reason.logName)")
        stopAudio(for: id)
    }

    /// Does nothing: the app's screens show the call as it is.
    public func reportUpdated(_ call: Call) {}

    /// Does what's asked at once: a call started or answered starts audio when it's the first call under way, and
    /// one ended stops it when it was the last. The center holds and mutes the call's media itself.
    public func request(
        _ request: CallSystemRequest,
        completion: @escaping @MainActor @Sendable (Result<Void, CallError>) -> Void
    ) {
        log.debug("Did \(public: request.logName) call \(redacted: request.callID) at once")
        switch request {
        case .start(let call): startAudio(for: call.id)
        case .answer(let id): startAudio(for: id)
        case .end(let id): stopAudio(for: id)
        case .setHeld, .setMuted: break
        }
        completion(.success(()))
    }

    private func startAudio(for id: UUID) {
        let wasSilent = audioCalls.isEmpty
        audioCalls.insert(id)
        if wasSilent {
            log.debug("Audio on, for call \(redacted: id), the first under way")
            _ = actionHandler?(.activateAudio)
        }
    }

    private func stopAudio(for id: UUID) {
        guard audioCalls.remove(id) != nil, audioCalls.isEmpty else { return }
        log.debug("Audio off: call \(redacted: id) was the last under way")
        _ = actionHandler?(.deactivateAudio)
    }
}
