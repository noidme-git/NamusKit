import Foundation
import NamusKitCore

extension CallCenter {
    // MARK: Pushes

    /// Rings a call a VoIP push brought, reporting it to the system before this returns, as iOS requires.
    ///
    /// Every push reports a call: a copy of the push for a call that's here is reported again, which the system
    /// takes as shown already; one for a call that ended is reported and ended at once; one that comes during
    /// another call when the policy doesn't allow a second is reported, then ended as busy.
    func receivePushedCall(_ incoming: IncomingCall, completion: @escaping @MainActor () -> Void) {
        if let call = records[incoming.id]?.call {
            log.debug("A push for call \(redacted: incoming.id), which is here already: reported again")
            system.reportIncomingCall(call) { _ in completion() }
            return
        }
        if hasEnded(incoming.id) {
            log.notice("A push for call \(redacted: incoming.id), which ended: reported and ended")
            system.reportDiscardedCall(completion: completion)
            return
        }
        // What the center asks of the system about this call waits until the system has it.
        let reported = Gate()
        systemRequests.enqueue { await reported.wait() }
        if isBusy {
            let call = Call(incoming, state: .incomingRinging)
            system.reportIncomingCall(call) { _ in
                reported.open()
                completion()
            }
            turnAway(incoming, reportingToSystem: true)
            return
        }
        log.info("Call \(redacted: incoming.id) came in by push, video \(incoming.hasVideo)")
        let ringing = admit(incoming)
        system.reportIncomingCall(ringing) { [weak self] result in
            reported.open()
            if case .failure(let error) = result {
                self?.systemDidNotShow(incoming.id, error)
            }
            completion()
        }
    }

    /// Ends a call a VoIP push says to end, such as one whose caller hung up before it was answered, reporting a
    /// call to the system before this returns, as iOS requires.
    ///
    /// The call is reported again, which the system takes as shown already, then ended for `reason`. A push for a
    /// call that isn't here, because it ended or never rang, is reported as a call that ends at once.
    func receivePushedEnd(of id: UUID, reason: CallEndReason, completion: @escaping @MainActor () -> Void) {
        guard let call = records[id]?.call else {
            log.notice("A push ends call \(redacted: id), which isn't here: reported and ended")
            system.reportDiscardedCall(completion: completion)
            return
        }
        log.debug("A push ends call \(redacted: id): reported again, then ended")
        system.reportIncomingCall(call) { _ in completion() }
        reportEnded(id, reason: reason)
    }

    // MARK: What the system does

    /// Does what the system's call screen performs, and says whether it was done.
    func perform(_ action: CallSystemAction) -> Bool {
        if let id = action.callID {
            log.debug("The system performs \(public: action.logName) for call \(redacted: id)")
        } else {
            log.debug("The system performs \(public: action.logName)")
        }
        let isDone = performAction(action)
        if !isDone, let id = action.callID {
            log.warning("Refused the system's \(public: action.logName) of call \(redacted: id)")
        }
        return isDone
    }

    private func performAction(_ action: CallSystemAction) -> Bool {
        switch action {
        case .start(let id):
            return records[id]?.call.direction == .outgoing
        case .answer(let id):
            return performAnswer(id)
        case .end(let id):
            performEnd(id)
            return true
        case .setHeld(let id, let isOnHold):
            return performHold(isOnHold, id)
        case .setMuted(let id, let isMuted):
            return performMute(isMuted, id)
        case .activateAudio, .deactivateAudio:
            performAudio(starts: action == .activateAudio)
            return true
        case .reset:
            log.warning("The system's call service reset: every call ends")
            for id in records.keys {
                end(id, reason: .failed, system: .none)
            }
            return true
        }
    }

    private func performAnswer(_ id: UUID) -> Bool {
        guard let call = records[id]?.call, call.direction == .incoming else { return false }
        guard call.state == .incomingRinging else {
            // Answered in the app already: this is the system following.
            log.debug("Call \(redacted: id) is answered already: the system follows")
            return true
        }
        guard (try? answerCall(id, requestingSystem: false)) != nil else { return false }
        log.info("The person answered call \(redacted: id) on the system's screen")
        return true
    }

    private func performEnd(_ id: UUID) {
        guard let call = records[id]?.call else {
            // A call the center ended already: the system follows.
            log.debug("Call \(redacted: id) ended already: the system follows")
            return
        }
        log.info("The person ended call \(redacted: id) on the system's screen")
        end(id, reason: Self.localEndReason(for: call), system: .none)
    }

    private func performMute(_ isMuted: Bool, _ id: UUID) -> Bool {
        guard records[id] != nil else { return false }
        if mute(id, isMuted) {
            log.info("\(public: isMuted ? "Muted" : "Unmuted") call \(redacted: id) on the system's screen")
        }
        return true
    }

    private func performHold(_ isOnHold: Bool, _ id: UUID) -> Bool {
        guard let call = records[id]?.call else { return false }
        guard (call.state == .held) != isOnHold else {
            log.debug("Call \(redacted: id) is \(public: call.state.logName) already: the system follows")
            return true
        }
        let isDone = isOnHold
            ? (try? hold(id, requestingSystem: false)) != nil
            : (try? resume(id, requestingSystem: false)) != nil
        if isDone {
            log.info("The system \(public: isOnHold ? "held" : "resumed") call \(redacted: id)")
        }
        return isDone
    }

    private func performAudio(starts: Bool) {
        log.debug("Call audio \(public: starts ? "starts" : "stops"), as the system's audio session says")
        let media = media
        mediaCommands.enqueue {
            if starts {
                await media.startAudio()
            } else {
                await media.stopAudio()
            }
        }
    }
}
