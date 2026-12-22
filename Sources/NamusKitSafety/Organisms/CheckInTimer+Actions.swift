import Foundation
import NamusKitCore

// MARK: What the person does

extension CheckInTimer {
    /// Starts check-ins on `plan`, replacing the plan running: the first falls due as the plan's schedule says.
    ///
    /// - Parameters:
    ///   - plan: When check-ins fall due, and how long a missed one waits.
    ///   - recipients: The people a missed check-in goes to; repeats count once.
    /// - Throws: ``SafetyError/noRecipients`` when there's no one to tell, ``SafetyError/invalidDuration`` or
    ///   ``SafetyError/invalidSchedule`` for a plan that can't run, and ``SafetyError/alreadyEscalated`` while a missed
    ///   check-in is open: check in first. ``SafetyError/storeUnavailable`` while the check-ins kept from before
    ///   can't be read yet, and ``SafetyError/storeFromNewerVersion`` while a newer version of the kit kept them.
    public func start(_ plan: Plan, alerting recipients: [Recipient]) throws(SafetyError) {
        reload()
        if let unreadableStore {
            log.warning("Didn't start check-ins: the ones kept from before can't be read yet")
            throw unreadableStore
        }
        if case .escalated = phase {
            log.warning("Didn't start check-ins: a missed check-in is open")
            throw .alreadyEscalated
        }
        let recipients = recipients.withoutRepeats
        guard !recipients.isEmpty else {
            log.warning("Didn't start check-ins: there's no one to tell")
            throw .noRecipients
        }
        let date = now()
        do {
            try plan.validate(startingAt: date, in: calendar)
        } catch {
            log.warning("Didn't start check-ins: \(error)")
            throw error
        }
        guard let due = plan.firstDue(startingAt: date, in: calendar) else { throw .invalidSchedule }
        reporter.cancel()
        self.plan = plan
        self.recipients = recipients
        log.info("Started check-ins for \(recipients.count) recipient(s), \(public: plan.logDescription)")
        move(to: .waiting(due: due))
    }

    /// The person is safe: answers the check-in due, or the next one when it's near enough, as the plan says.
    ///
    /// After a missed check-in went to the recipients, the all-clear goes to them. A check-in too early to count, on a
    /// calendar schedule, is noted in ``lastCheckInDate`` and changes nothing else. Does nothing while no check-ins
    /// are running.
    public func checkIn() {
        reload()
        guard !isWaitingForStore else {
            log.error("Couldn't check in: the check-ins kept from before can't be read yet")
            return
        }
        let date = now()
        switch phase {
        case .idle:
            log.debug("No check-ins running: the check-in does nothing")
        case .waiting(let due):
            lastCheckInDate = date
            guard let plan, plan.countsEarlyCheckIn(at: date, for: due) else {
                log.info("Checked in too early to count for the next check-in")
                save()
                return
            }
            log.info("Checked in before the check-in fell due")
            advance(afterCheckInAt: date, answering: due)
        case .due(let since, _):
            lastCheckInDate = date
            if reporter.isWaitingForLocation {
                log.info("Checked in as the missed check-in waited for a location: it won't go")
            } else {
                log.info("Checked in")
            }
            reporter.cancel()
            advance(afterCheckInAt: date, answering: since)
        case .escalated(let due):
            lastCheckInDate = date
            log.info("Checked in after the missed check-in went: sending the all-clear")
            advance(afterCheckInAt: date, answering: due)
            reporter.end()
        }
    }

    /// Puts the check-in off for `duration`: one that's due falls due again then, with its full grace period, and the
    /// next one waiting falls due that much later.
    ///
    /// - Throws: ``SafetyError/invalidDuration`` when `duration` isn't positive, ``SafetyError/notRunning`` while no
    ///   check-ins are running, ``SafetyError/alreadyEscalated`` once the missed check-in has gone,
    ///   ``SafetyError/storeUnavailable`` while the check-ins kept from before can't be read yet, and
    ///   ``SafetyError/storeFromNewerVersion`` while a newer version of the kit kept them.
    public func snooze(for duration: Duration) throws(SafetyError) {
        guard duration > .zero else {
            log.warning("Didn't snooze the check-in: the time isn't positive")
            throw .invalidDuration
        }
        reload()
        if let unreadableStore {
            log.warning("Didn't snooze: the check-ins kept from before can't be read yet")
            throw unreadableStore
        }
        switch phase {
        case .idle:
            log.warning("Didn't snooze: no check-ins are running")
            throw .notRunning
        case .escalated:
            log.warning("Didn't snooze: the missed check-in has gone")
            throw .alreadyEscalated
        case .waiting(let due):
            log.info("Snoozed the next check-in")
            move(to: .waiting(due: due.addingTimeInterval(duration.timeInterval)))
        case .due:
            reporter.cancel()
            log.info("Snoozed the check-in due")
            move(to: .waiting(due: now().addingTimeInterval(duration.timeInterval)))
        }
    }

    /// Stops the check-ins: none falls due any more. A missed check-in that went stays open until the person checks
    /// in, which sends the all-clear.
    public func stop() {
        reload()
        guard !isWaitingForStore else {
            log.error("Couldn't stop the check-ins: the ones kept from before can't be read yet")
            return
        }
        guard plan != nil || phase != .idle else {
            log.debug("No check-ins running: the stop does nothing")
            return
        }
        plan = nil
        if case .escalated = phase {
            log.info("Stopped check-ins: the missed check-in stays open until the person checks in")
            save()
            return
        }
        reporter.cancel()
        log.info("Stopped check-ins")
        move(to: .idle)
    }

    /// Tries again now every alert of the timer's that's waiting to be tried again, or that it gave up on after as many
    /// failures as its retry policy allows, as from a Try Again button, and the escalation scheduler too.
    public func retry() {
        reload()
        let count = reporter.retryNow()
        let retriesEscalation = retryEscalationNow()
        if count > 0 {
            log.info("Trying \(count) alert(s) again now")
        }
        if retriesEscalation {
            log.info("Trying the escalation scheduler again now")
        }
        if count == 0, !retriesEscalation {
            log.debug("No alert to try again")
        }
    }
}
