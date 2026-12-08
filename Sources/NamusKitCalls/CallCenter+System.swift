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
            log.info("A push for call \(redacted: incoming.id), which is here already")
            system.reportIncomingCall(call) { _ in completion() }
            return
        }
        if hasEnded(incoming.id) {
            log.info("A push for call \(redacted: incoming.id), which ended: reported and ended")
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
            turnAway(incoming)
            return
        }
        let ringing = admit(incoming)
        system.reportIncomingCall(ringing) { [weak self] result in
            reported.open()
            if case .failure(let error) = result {
                self?.systemDidNotShow(incoming.id, error)
            }
            completion()
        }
    }

    // MARK: What the system does

    /// Does what the system's call screen performs, and says whether it was done.
    func perform(_ action: CallSystemAction) -> Bool {
        log.debug("The system performs \(public: action.logName)")
        switch action {
        case .start(let id):
            return records[id]?.call.direction == .outgoing
        case .answer(let id):
            return performAnswer(id)
        case .end(let id):
            if let call = records[id]?.call {
                end(id, reason: Self.localEndReason(for: call), system: .none)
            }
            // A call the center ended already: the system follows.
            return true
        case .setHeld(let id, let isOnHold):
            return performHold(isOnHold, id)
        case .setMuted(let id, let isMuted):
            guard records[id] != nil else { return false }
            mute(id, isMuted)
            return true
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
            return true
        }
        return (try? answerCall(id, requestingSystem: false)) != nil
    }

    private func performHold(_ isOnHold: Bool, _ id: UUID) -> Bool {
        guard let call = records[id]?.call else { return false }
        guard (call.state == .held) != isOnHold else { return true }
        return isOnHold
            ? (try? hold(id, requestingSystem: false)) != nil
            : (try? resume(id, requestingSystem: false)) != nil
    }

    private func performAudio(starts: Bool) {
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
