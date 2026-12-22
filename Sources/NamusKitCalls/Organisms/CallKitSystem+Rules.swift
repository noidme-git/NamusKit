import Foundation
import NamusKitCore

// What the system performs, and the bookkeeping CallKit's rules need: the same on every platform, so the rules are
// tested with a fake call service. On iOS, CallKit's delegate hands each action here.
extension CallKitSystem {
    // MARK: What the system performs

    /// The system's call service restarted: every call and action is gone.
    func systemDidReset() {
        // The center the reset is handed to warns of it; this notes what the system drops of its own.
        log.debug("The system's call service reset: every call and held Accept is dropped")
        heldAnswers.removeAll().forEach { $0.drop() }
        outgoingCalls.removeAll()
        appCalls.removeAll()
        systemHeldCalls.removeAll()
        discardedCalls.removeAll()
        applyRecents()
        _ = perform(.reset)
    }

    /// The system started this device's call `id`, which it shows connecting, named as the app names it.
    func performStart(_ id: UUID, action: any CallScreenAction) {
        guard let call = outgoingCalls[id] else {
            log.warning("CallKit started call \(redacted: id), which the app isn't making: failed")
            forget(id)
            action.fail()
            return
        }
        guard perform(.start(id)) else {
            // The center warns of a start it refuses.
            log.debug("Failed CallKit's start of call \(redacted: id): the app refused it")
            forget(id)
            action.fail()
            return
        }
        log.debug("CallKit started call \(redacted: id)")
        action.fulfill()
        // The screen names the call as the app does, rather than by its handle.
        service.reportUpdated(id, showing: Self.screen(for: call))
    }

    /// The person answered call `id`: the Accept is held until the call connects.
    func performAnswer(_ id: UUID, answer: any CallScreenAnswer) {
        if perform(.answer(id)) {
            holdAnswer(answer, of: id)
        } else {
            log.debug("Failed CallKit's answer of call \(redacted: id): the app refused it")
            answer.fail()
        }
    }

    /// The person ended or declined call `id`.
    func performEnd(_ id: UUID, action: any CallScreenAction) {
        log.debug("CallKit ends call \(redacted: id)")
        forget(id)
        _ = perform(.end(id))
        action.fulfill()
    }

    /// Call `id` goes on hold or comes off it: the person's choice, the app's request, or the system's for another
    /// call. A hold for a call that isn't the app's, such as a phone call, is taken back once that call is over.
    func performSetHeld(_ id: UUID, isOnHold: Bool, action: any CallScreenAction) {
        let isDone = perform(.setHeld(id, isOnHold: isOnHold))
        if !isOnHold {
            systemHeldCalls.remove(id)
        } else if isDone, HeldCallRecovery.isHeldForOtherCall(
            id,
            appCalls: appCalls.union(discardedCalls),
            observed: service.observedCalls
        ) {
            log.info("Call \(redacted: id) is held for a call that isn't the app's")
            systemHeldCalls.insert(id)
        }
        if isDone {
            action.fulfill()
        } else {
            log.debug("""
                Failed CallKit's \(public: isOnHold ? "hold" : "resume") of call \(redacted: id): the app refused it
                """)
            action.fail()
        }
    }

    /// The person muted or unmuted call `id`.
    func performSetMuted(_ id: UUID, isMuted: Bool, action: any CallScreenAction) {
        if perform(.setMuted(id, isMuted: isMuted)) {
            action.fulfill()
        } else {
            log.debug("Failed CallKit's mute of call \(redacted: id): the app refused it")
            action.fail()
        }
    }

    /// An action, `name`, wasn't answered in time. The held Accept of call `answered`, when it was one, is dropped:
    /// it's neither fulfilled nor failed.
    func actionTimedOut(_ name: String, answerOf answered: UUID?) {
        if let answered {
            heldAnswers.release(answered)?.drop()
        }
        log.warning("CallKit's \(public: name) timed out")
    }

    /// A call on the device changed: once no other is left, the calls the system held for one come off hold, after
    /// ``resumeDelay`` for the system's own "off hold".
    func observedCallChanged(_ id: UUID, hasEnded: Bool) {
        guard !systemHeldCalls.isEmpty, hasEnded, !systemHeldCalls.contains(id) else { return }
        log.debug("Another call on the device ended: held calls come off hold shortly if none is left")
        let stopwatch = stopwatch
        Task { [weak self] in
            do {
                try await stopwatch.sleep(for: Self.resumeDelay)
            } catch {
                return
            }
            self?.resumeSystemHeldCalls()
        }
    }

    func perform(_ action: CallSystemAction) -> Bool {
        actionHandler?(action) ?? false
    }

    // MARK: Bookkeeping

    /// The call is off the system's screen: a held Accept of it fails.
    func forget(_ id: UUID) {
        heldAnswers.end(id)?.fail()
        outgoingCalls[id] = nil
        appCalls.remove(id)
        systemHeldCalls.remove(id)
    }

    /// The system's recent calls as the app configured them, except while a discarded call is up. Set only when
    /// that changes: each new configuration goes to the system's call service, which resets the provider when it's
    /// down.
    func applyRecents() {
        let includes = includesCallsInRecents && discardedCalls.isEmpty
        guard service.includesCallsInRecents != includes else { return }
        log.debug("The system's recent calls keep calls: \(includes)")
        service.includesCallsInRecents = includes
    }

    /// Holds the system's Accept of call `id` until the call connects, or until shortly before CallKit would end the
    /// call for it: then the call's timer starts early, and the call goes on. A call that connected already is let
    /// go at once.
    func holdAnswer(_ answer: any CallScreenAnswer, of id: UUID) {
        if let date = heldAnswers.connectedDate(of: id) {
            log.debug("Call \(redacted: id) connected already: its Accept is let go at once")
            answer.fulfill(connectedAt: date)
            return
        }
        let wait = HeldAnswers<HeldAnswer>.wait(until: answer.timeoutDate, now: now())
        log.debug("Holding the Accept of call \(redacted: id) until it connects, for at most \(wait)")
        let stopwatch = stopwatch
        let deadline = Task { [weak self] in
            do {
                try await stopwatch.sleep(for: wait)
            } catch {
                return
            }
            // Let go meanwhile, on the main actor, after the sleep ended.
            guard !Task.isCancelled, let self, let held = self.heldAnswers.release(id) else { return }
            self.log.notice("Call \(redacted: id) didn't connect before CallKit's limit: its Accept is let go")
            held.letGo(connectedAt: self.now())
        }
        heldAnswers.hold(HeldAnswer(answer: answer, deadline: deadline), for: id)?.letGo(connectedAt: now())
    }

    /// Takes off hold the calls the system held for another call, once no other call is going.
    func resumeSystemHeldCalls() {
        for id in HeldCallRecovery.callsToResume(systemHeld: systemHeldCalls, observed: service.observedCalls) {
            log.info("Call \(redacted: id) held for another call, which ended: taken off hold")
            let log = log
            submit(.setHeld(id, isOnHold: false)) { result in
                if case .failure(let error) = result {
                    log.warning("The system kept call \(redacted: id) on hold: \(error)")
                }
            }
        }
    }
}
