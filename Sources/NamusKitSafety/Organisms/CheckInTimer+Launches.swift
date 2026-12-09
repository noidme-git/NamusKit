import Foundation

// MARK: Launches

extension CheckInTimer {
    /// Reads the check-ins kept from before, if they couldn't be read when the timer was made, as before the device's
    /// first unlock after a restart, and picks them up: the timer shows them and goes on with them. Does nothing once
    /// they've been read.
    ///
    /// Every method of the timer reads them first, so call this when the app can read protected files again, such as
    /// when protected data becomes available, to show the check-ins without waiting for the person.
    public func reload() {
        guard isWaitingForStore, var saved else { return }
        let loaded = saved.load()
        self.saved = saved
        switch loaded {
        case .unavailable:
            log.debug("The check-ins kept from before still can't be read")
            return
        case .nothing:
            log.notice("Read what the check-ins kept from before: nothing")
        case .value(let record):
            reporter.restore(record.reporter)
            pickUp(record)
        }
        isWaitingForStore = false
        takeUp()
        publishState()
    }

    /// Takes in what the timer kept from before.
    func pickUp(_ record: Record) {
        plan = record.plan
        recipients = record.recipients
        lastCheckInDate = record.lastCheckInDate
        phase = record.phase
        incident = record.reporter.incident
        nextMissedCheckIn = record.nextMissedCheckIn
        escalationTarget = record.escalationTarget
        heldEscalations = record.heldEscalations
        log.notice("Picked up the check-ins kept from before: \(public: record.phase.logName)")
    }

    /// Goes on from where the check-ins stand, once what was kept is read: the alerts on their way, the next step, the
    /// prompts, which a run before may have left either of, and the escalation scheduler.
    func takeUp() {
        scheduledPrompts = [promptIDs.due: .distantPast, promptIDs.warning: .distantPast]
        state = currentState
        reporter.resume()
        armTimer()
        updatePrompts()
        updateEscalation()
    }
}
