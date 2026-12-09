import Foundation
import NamusKitCore

// MARK: Steps

extension CheckInTimer {
    /// Moves to the check-in after the one due at `due`, or ends the plan when there's none.
    func advance(afterCheckInAt date: Date, answering due: Date) {
        guard let plan, let next = plan.nextDue(afterCheckInAt: date, answering: due, in: calendar) else {
            if plan != nil {
                log.info("The check-in plan is over")
            }
            plan = nil
            move(to: .idle)
            return
        }
        move(to: .waiting(due: next))
    }

    /// Moves to `newPhase`: arms its timer, schedules its prompts and its escalation, keeps it, and shows it.
    func move(to newPhase: Phase) {
        phase = newPhase
        armTimer()
        updatePrompts()
        updateEscalation()
        save()
        publishState()
    }

    /// Waits for the phase's next step: its check-in falling due, or its grace running out.
    func armTimer() {
        timer?.cancel()
        timer = nil
        let target: Date
        switch phase {
        case .waiting(let due): target = due
        case .due(_, let escalatesAt): target = escalatesAt
        case .idle, .escalated: return
        }
        let wait = Duration.seconds(max(target.timeIntervalSince(now()), 0))
        log.debug("Waiting for the check-ins' next step, from \(public: phase.logName)")
        timer = TimedStep(at: stopwatch.elapsed + wait, on: stopwatch) { [weak self] in
            self?.timerFired()
        }
    }

    /// Takes the next step when the timer runs out: a check-in falls due, or its grace runs out.
    func timerFired() {
        timer = nil
        switch phase {
        case .waiting(let due):
            let grace = plan?.gracePeriod ?? .zero
            log.info("A check-in fell due: it goes to the recipients in \(grace) unless the person checks in")
            move(to: .due(since: due, escalatesAt: due.addingTimeInterval(grace.seconds)))
        case .due:
            escalate()
        case .idle, .escalated:
            break
        }
    }

    /// Tells the recipients about the missed check-in, with where the person is, as the alert the escalation scheduler
    /// was given, if any.
    func escalate() {
        log.info("Missed a check-in: telling \(recipients.count) recipient(s)")
        reporter.locationSettings = policy.locationSettings
        reporter.retry = policy.retry
        reporter.prepare()
        reporter.raise(
            .missedCheckIn,
            id: nextMissedCheckIn.incident,
            alertID: nextMissedCheckIn.alert,
            alerting: recipients,
            locationDeadline: stopwatch.elapsed + policy.locationTimeLimit
        )
    }

    /// Follows the reporter: the missed check-in it raised, and how its alerts are getting on.
    func reporterChanged() {
        if let current = reporter.incident {
            incident = current
            if case .due(let since, _) = phase, current.isOngoing {
                // The missed check-in went: the next one goes with identifiers of its own.
                phase = .escalated(due: since)
                nextMissedCheckIn = MissedCheckInIDs()
                armTimer()
                updatePrompts()
            }
        }
        save()
        publishState()
    }

    /// The state the phase and the latest missed check-in make.
    var currentState: State {
        switch phase {
        case .idle: .idle
        case .waiting(let due): .waiting(due: due)
        case .due(let since, let escalatesAt): .due(since: since, escalatesAt: escalatesAt)
        case .escalated: incident.map(State.escalated) ?? .idle
        }
    }

    /// Shows the present state, and tells every stream of updates, when it changed.
    func publishState() {
        let newState = currentState
        guard newState != state else { return }
        if newState.logName != state.logName {
            log.debug("The check-ins went from \(public: state.logName) to \(public: newState.logName)")
        }
        state = newState
        for continuation in subscribers.values {
            continuation.yield(newState)
        }
    }

    /// Keeps what the next launch needs, or forgets it when nothing is left: no plan, no open missed check-in, no
    /// alert on its way, and nothing with the escalation scheduler.
    func save() {
        let record = Record(
            plan: plan,
            recipients: recipients,
            phase: phase,
            lastCheckInDate: lastCheckInDate,
            reporter: reporter.record,
            nextMissedCheckIn: nextMissedCheckIn,
            scheduledEscalation: scheduledEscalation
        )
        let isWorthKeeping = plan != nil || phase != .idle || record.reporter.pending != nil
            || !record.reporter.queue.isEmpty || scheduledEscalation != nil
        saved?.keep(isWorthKeeping ? record : nil)
    }
}

extension CheckInTimer {
    /// Where the timer stands, as it keeps it.
    enum Phase: Sendable, Hashable, Codable {
        case idle
        case waiting(due: Date)
        case due(since: Date, escalatesAt: Date)
        /// The missed check-in due at `due` went to the recipients.
        case escalated(due: Date)

        /// The phase's name, for logs.
        var logName: String {
            switch self {
            case .idle: "idle"
            case .waiting: "waiting"
            case .due: "due"
            case .escalated: "escalated"
            }
        }
    }

    /// The identifiers a missed check-in goes with, chosen ahead, so the alert the escalation scheduler holds and the
    /// one the timer sends itself are one alert.
    struct MissedCheckInIDs: Sendable, Hashable, Codable {
        /// Identifies the incident the missed check-in opens.
        var incident = UUID()
        /// Identifies its alert.
        var alert = UUID()
    }

    /// A missed check-in handed to the escalation scheduler: the alert, dated when it goes, and who to.
    struct Escalation: Sendable, Hashable, Codable {
        /// The alert.
        var alert: SafetyAlert
        /// Who it goes to.
        var recipients: [Recipient]
    }

    /// What the timer keeps between launches.
    struct Record: Sendable, Hashable, Codable {
        var plan: Plan?
        var recipients: [Recipient]
        var phase: Phase
        var lastCheckInDate: Date?
        var reporter: IncidentReporter.Record
        var nextMissedCheckIn: MissedCheckInIDs
        var scheduledEscalation: Escalation?
    }
}
