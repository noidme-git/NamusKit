import Foundation
import NamusKitCore

extension CallCenter {
    // MARK: What happens elsewhere

    /// Rings a call that came in through the app's own signalling, on the system's call screen, and has the media
    /// engine get its media ready (``CallMediaEngine/prepare(_:)``).
    ///
    /// A call that's here already, such as one a VoIP push rang first, is left as it is. A call that comes in
    /// during another rings only when the policy's call waiting allows. Either way it returns once the media engine
    /// has the call, so what came with it, such as its offer, can go to the media then, and never before.
    ///
    /// - Returns: The call as it is once the system and the media engine have it: ringing, or ended when it ended
    ///   meanwhile.
    /// - Throws: ``CallError/busy`` when the policy turns the call away, now or when a push brought it first: tell
    ///   the caller. The call comes through ``updates()`` once, ended as ``CallEndReason/busy``.
    ///   ``CallError/callEnded`` for a late copy of a call that ended otherwise. When the system won't ring it, why,
    ///   such as ``CallError/filteredByFocus``; the call then ends as ``CallEndReason/silenced`` or
    ///   ``CallEndReason/failed``.
    public func reportIncomingCall(_ incoming: IncomingCall) async throws(CallError) -> Call {
        if let call = records[incoming.id]?.call {
            log.debug("Call \(redacted: incoming.id) came in again: it's here already, as it is")
            await mediaCommands.waitUntilIdle()
            return latest(incoming.id) ?? call
        }
        if let ended = latest(incoming.id) {
            let error: CallError = ended.state == .ended(.busy) ? .busy : .callEnded
            log.debug("A late copy of call \(redacted: incoming.id), which ended: \(error)")
            throw error
        }
        guard !isBusy else {
            // The system never had the call, so it isn't told.
            turnAway(incoming, reportingToSystem: false)
            throw .busy
        }
        log.info("Call \(redacted: incoming.id) came in, video \(incoming.hasVideo)")
        let ringing = admit(incoming)
        let system = system
        let shown: Result<Void, CallError> = await systemRequests.run { @MainActor in
            await withCheckedContinuation { continuation in
                system.reportIncomingCall(ringing) { continuation.resume(returning: $0) }
            }
        }
        if case .failure(let error) = shown {
            systemDidNotShow(incoming.id, error)
            throw error
        }
        // The media's prepare was asked for as the call was admitted, before this wait.
        await mediaCommands.waitUntilIdle()
        return latest(incoming.id) ?? ringing
    }

    /// The other side answered this device's call, which now connects, or is connected when its media came through
    /// while it rang.
    public func reportAnswered(_ id: UUID) {
        guard (try? transition(id, .remoteAnswered)) != nil else { return }
        log.info("The other side answered call \(redacted: id)")
    }

    /// The call's media is through: the call is connected. A call on hold is connected when it's resumed, and one
    /// that still rings is connected as it's answered.
    ///
    /// As the call is first connected, its ``Call/connectedDate`` is set and the system's call timer starts.
    public func reportConnected(_ id: UUID) {
        guard let call = try? transition(id, .connected) else { return }
        log.info("The media of call \(redacted: id) is through: \(public: call.state.logName)")
    }

    /// The call's media dropped: the call reconnects, with the policy's reconnect time to get its connection
    /// back. A call that still rings waits for its media to come through again.
    public func reportConnectionLost(_ id: UUID) {
        guard let call = try? transition(id, .connectionLost) else { return }
        log.warning("Call \(redacted: id) lost its media: \(public: call.state.logName)")
    }

    /// The call ended elsewhere: the other side hung up, declined or was busy, or the signalling failed.
    public func reportEnded(_ id: UUID, reason: CallEndReason) {
        guard records[id] != nil else {
            log.debug("Call \(redacted: id) isn't live: its end elsewhere, \(public: reason.logName), changes nothing")
            return
        }
        log.info("Call \(redacted: id) ended elsewhere: \(public: reason.logName)")
        end(id, reason: reason, system: .report)
    }
}
