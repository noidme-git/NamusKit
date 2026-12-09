import Foundation

// MARK: Escalation scheduler

extension CheckInTimer {
    /// Sets what the escalation scheduler should hold for the present phase: the next missed check-in, dated the latest
    /// the timer would send it itself, while check-ins wait or one is due; nothing once they stop. Once a missed
    /// check-in has gone, what the scheduler holds stays until the person checks in.
    func updateEscalation() {
        guard escalations != nil else { return }
        let wanted: Escalation?
        switch phase {
        case .idle:
            wanted = nil
        case .waiting(let due):
            wanted = escalation(after: due.addingTimeInterval((plan?.gracePeriod ?? .zero).seconds))
        case .due(_, let escalatesAt):
            wanted = escalation(after: escalatesAt)
        case .escalated:
            return
        }
        guard wanted != escalationTarget else { return }
        escalationTarget = wanted
        let previous = escalationSync
        previous?.cancel()
        escalationSync = Task { [weak self] in
            await previous?.value
            await self?.syncEscalation()
        }
    }

    /// The missed check-in for a grace period that runs out at `escalatesAt`, dated once the wait for a location has
    /// run out too.
    private func escalation(after escalatesAt: Date) -> Escalation {
        let date = escalatesAt.addingTimeInterval(max(policy.locationTimeLimit, .zero).seconds)
        let alert = SafetyAlert(
            id: nextMissedCheckIn.alert,
            incidentID: nextMissedCheckIn.incident,
            kind: .missedCheckIn,
            date: date
        )
        return Escalation(alert: alert, recipients: recipients)
    }

    /// Brings the escalation scheduler to the target: removes what it holds for another incident, then schedules the
    /// target. A call that fails is tried again as the retry policy says, until a newer target takes over.
    private func syncEscalation() async {
        var failures = 0
        while !Task.isCancelled, let escalations, scheduledEscalation != escalationTarget {
            let target = escalationTarget
            do {
                if let held = scheduledEscalation, held.alert.incidentID != target?.alert.incidentID {
                    try await escalations.removeAlert(forIncident: held.alert.incidentID)
                    scheduledEscalation = nil
                    log.info("Removed the missed check-in the escalation scheduler held: it won't go")
                    save()
                }
                if let target, scheduledEscalation != target {
                    try await escalations.schedule(target.alert, at: target.alert.date, to: target.recipients)
                    scheduledEscalation = target
                    log.info("""
                        Gave the escalation scheduler the next missed check-in \(redacted: target.alert.incidentID), \
                        for \(target.recipients.count) recipient(s)
                        """)
                    save()
                }
                failures = 0
            } catch {
                // Replaced while it was with the scheduler: the newer sync works from what's known to be held.
                guard !Task.isCancelled else { return }
                failures += 1
                guard policy.retry.allowsRetry(afterFailures: failures) else {
                    log.error("""
                        Gave up handing the missed check-in to the escalation scheduler after \(failures) failure(s), \
                        so it goes only while the app runs: \(error)
                        """)
                    return
                }
                let delay = policy.retry.delay(afterFailures: failures, randomUnit: Double.random(in: 0..<1))
                log.warning("Couldn't update the escalation scheduler, failure \(failures): \(error)")
                log.debug("Trying the escalation scheduler again in \(delay)")
                do {
                    try await stopwatch.sleep(for: delay)
                } catch {
                    return
                }
            }
        }
    }

    /// Removes what the escalation scheduler holds, once, as a data wipe does: no missed check-in goes for check-ins
    /// that are gone.
    func removeEscalationForWipe() async {
        let sync = escalationSync
        escalationSync = nil
        escalationTarget = nil
        sync?.cancel()
        // A call already with the scheduler finishes first, so the removal comes after it.
        await sync?.value
        guard let escalations, let held = scheduledEscalation else { return }
        scheduledEscalation = nil
        do {
            try await escalations.removeAlert(forIncident: held.alert.incidentID)
            log.info("Removed the missed check-in the escalation scheduler held, for a data wipe")
        } catch {
            log.error("Couldn't remove the missed check-in the escalation scheduler holds, for a data wipe: \(error)")
        }
    }
}
