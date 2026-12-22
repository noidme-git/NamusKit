import Foundation
import NamusKitCore

// MARK: Escalation scheduler

extension CheckInTimer {
    /// Sets what the escalation scheduler should hold for the present phase: the next missed check-in, dated the latest
    /// the timer would send it itself, while check-ins wait or one is due; nothing once they stop. Once a missed
    /// check-in has gone, what the scheduler holds stays until the person checks in. A new target is tried at once,
    /// without waiting out a retry.
    func updateEscalation() {
        guard escalations != nil, !isWaitingForStore else { return }
        let wanted: Escalation?
        switch phase {
        case .idle:
            wanted = nil
        case .waiting(let due):
            wanted = escalation(after: due.addingTimeInterval((plan?.gracePeriod ?? .zero).timeInterval))
        case .due(_, let escalatesAt):
            wanted = escalation(after: escalatesAt)
        case .escalated:
            wanted = escalationTarget
        }
        if wanted != escalationTarget {
            escalationTarget = wanted
            resetEscalationRetries()
        }
        syncEscalation()
    }

    /// The missed check-in for a grace period that runs out at `escalatesAt`, dated once the wait for a location has
    /// run out too.
    private func escalation(after escalatesAt: Date) -> Escalation {
        let date = escalatesAt.addingTimeInterval(max(policy.locationTimeLimit, .zero).timeInterval)
        let alert = SafetyAlert(
            id: nextMissedCheckIn.alert,
            incidentID: nextMissedCheckIn.incident,
            kind: .missedCheckIn,
            date: date
        )
        return Escalation(alert: alert, recipients: recipients)
    }

    /// Makes the next call that brings the escalation scheduler to the target, unless one is with the scheduler or
    /// waits to be tried again.
    ///
    /// A call with the scheduler is never cancelled, as one cut off may still have reached it: the target is read
    /// again once it answers. Before a schedule goes, its incident is kept as possibly held, so a later target without
    /// it removes it even if the answer never came.
    func syncEscalation() {
        guard let escalations, case .idle = escalationSync, !isWaitingForStore,
              let call = heldEscalations.nextCall(toward: escalationTarget) else { return }
        heldEscalations.willMake(call)
        if case .schedule(let escalation) = call {
            log.debug("Handing \(redacted: escalation.incidentID) to the escalation scheduler: it counts as held now")
            save()
        }
        let task = Task { [weak self] in
            let failure: (any Error)?
            do {
                switch call {
                case .schedule(let escalation):
                    try await escalations.schedule(
                        escalation.alert,
                        at: escalation.alert.date,
                        to: escalation.recipients
                    )
                case .remove(let incidentID):
                    try await escalations.removeAlert(forIncident: incidentID)
                }
                failure = nil
            } catch {
                failure = error
            }
            self?.finish(call, failure: failure)
        }
        escalationSync = .calling(task)
    }

    /// Takes in what came of `call`: notes what the scheduler holds and makes the next call, or waits to try again.
    private func finish(_ call: EscalationCall, failure: (any Error)?) {
        escalationSync = .idle
        guard let failure else {
            heldEscalations.didMake(call, toward: escalationTarget)
            escalationFailures = 0
            switch call {
            case .schedule(let escalation) where escalation == escalationTarget:
                log.info("""
                    Gave the escalation scheduler the next missed check-in \(redacted: escalation.incidentID), \
                    for \(escalation.recipients.count) recipient(s)
                    """)
            case .schedule(let escalation):
                log.debug("The missed check-in \(redacted: escalation.incidentID) changed on its way to the scheduler")
            case .remove:
                log.info("Removed the missed check-in the escalation scheduler held: it won't go")
            }
            save()
            syncEscalation()
            return
        }
        // A newer target came while the call was with the scheduler: try it at once.
        guard heldEscalations.nextCall(toward: escalationTarget) == call else {
            log.warning("Couldn't update the escalation scheduler: \(failure)")
            log.debug("The missed check-in to hand over changed meanwhile: trying the scheduler again now")
            syncEscalation()
            return
        }
        escalationFailures += 1
        let failures = escalationFailures
        guard policy.retry.allowsRetry(afterFailures: failures) else {
            escalationSync = .gaveUp
            log.error("""
                Gave up handing the missed check-in to the escalation scheduler after \(failures) failure(s), \
                so it goes only while the app runs: \(failure)
                """)
            return
        }
        let delay = policy.retry.delay(afterFailures: failures, randomUnit: randomUnit())
        log.warning("Couldn't update the escalation scheduler, failure \(failures): \(failure)")
        log.debug("Trying the escalation scheduler again in \(delay)")
        escalationSync = .waitingToRetry(TimedStep(at: stopwatch.elapsed + delay, on: stopwatch) { [weak self] in
            self?.escalationSync = .idle
            self?.syncEscalation()
        })
    }

    /// Ends a wait to try the escalation scheduler again, or a give-up, and starts the count of failures over, so the
    /// next call goes at once. A call with the scheduler goes on.
    private func resetEscalationRetries() {
        escalationFailures = 0
        switch escalationSync {
        case .waitingToRetry(let retry):
            retry.cancel()
            escalationSync = .idle
        case .gaveUp:
            escalationSync = .idle
        case .idle, .calling:
            break
        }
    }

    /// Tries the escalation scheduler again now when a call to it waits to be tried again, or the timer gave up on it.
    ///
    /// - Returns: Whether a call goes now.
    func retryEscalationNow() -> Bool {
        switch escalationSync {
        case .waitingToRetry, .gaveUp:
            resetEscalationRetries()
            syncEscalation()
            if case .calling = escalationSync { return true }
            return false
        case .idle, .calling:
            return false
        }
    }

    /// Hands what the escalation scheduler may hold to the retrying sync for a data wipe: it's all removed, and only
    /// the incidents it may hold are kept until it is, without the alert or its recipients.
    func removeEscalationsForWipe() {
        escalationTarget = nil
        heldEscalations.keepIncidentsOnly()
        guard escalations != nil, !heldEscalations.isEmpty else { return }
        log.notice("The escalation scheduler's missed check-ins are removed until it answers, even after the wipe")
        resetEscalationRetries()
        syncEscalation()
    }
}

extension CheckInTimer {
    /// Where the timer's work with the escalation scheduler stands.
    enum EscalationSync {
        /// No call is with the scheduler or waits to be tried again: the next change makes one.
        case idle
        /// A call is with the scheduler.
        case calling(Task<Void, Never>)
        /// A call failed, and the next is tried once the step runs.
        case waitingToRetry(TimedStep)
        /// The timer gave up after as many failures as its retry policy allows, until the target changes or the app
        /// asks to try again.
        case gaveUp
    }
}

// MARK: Hand-off

extension CheckInTimer {
    /// Waits until the latest change has reached the prompts and the escalation scheduler: the prompts are scheduled
    /// or removed, and the scheduler holds the next missed check-in, or nothing, or a call to it failed and waits to
    /// be tried again. Returns after `timeLimit` at the latest; what's left goes on while the app runs.
    ///
    /// ``checkIn()``, ``snooze(for:)`` and the other changes return at once, and hand the change on in the background.
    /// An app that makes them while it's in the background, such as from a notification's action or an App Intent,
    /// calls this before it tells the system it's done, so the app isn't suspended while the app's server still holds
    /// the missed check-in at its old date, to go to the recipients after the person said they're safe.
    /// ``CheckInActions`` does so for its buttons.
    ///
    /// - Parameter timeLimit: The longest it waits; 20 seconds by default, which leaves room within the time the
    ///   system gives an app for a notification's action.
    public func waitForHandOff(timeLimit: Duration = .seconds(20)) async {
        let stopwatch = stopwatch
        let (ended, continuation) = AsyncStream.makeStream(of: Bool.self)
        Task {
            await self.handOff()
            continuation.yield(true)
        }
        let limit = Task {
            try? await stopwatch.sleep(for: timeLimit)
            continuation.yield(false)
        }
        var isHandedOff = false
        for await handedOff in ended {
            isHandedOff = handedOff
            break
        }
        continuation.finish()
        limit.cancel()
        if !isHandedOff {
            log.notice("Stopped waiting for the hand-off after \(timeLimit): it goes on while the app runs")
        } else if escalations != nil, heldEscalations.nextCall(toward: escalationTarget) != nil {
            log.debug("The escalation scheduler hasn't taken the latest change: it's tried again while the app runs")
        } else {
            log.debug("Handed the latest change to the prompts and the escalation scheduler")
        }
    }

    /// Waits for the prompts' latest change, then for each call to the escalation scheduler until none is with it.
    private func handOff() async {
        await promptChange?.value
        while case .calling(let call) = escalationSync {
            await call.value
        }
    }
}
