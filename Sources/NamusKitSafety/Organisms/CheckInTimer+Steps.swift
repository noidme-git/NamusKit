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

    /// Moves to `newPhase`: arms its timer, schedules its prompts, keeps it, and shows it.
    func move(to newPhase: Phase) {
        phase = newPhase
        armTimer()
        updatePrompts()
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
        log.debug("The check-ins' next step, from \(public: phase.logName), is in \(wait)")
        let deadline = stopwatch.elapsed + wait
        timer = Task { [weak self, stopwatch] in
            do {
                try await stopwatch.sleep(until: deadline)
            } catch {
                return
            }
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

    /// Tells the recipients about the missed check-in, with where the person is.
    func escalate() {
        log.info("Missed a check-in: telling \(recipients.count) recipient(s)")
        reporter.locationSettings = policy.locationSettings
        reporter.retry = policy.retry
        reporter.prepare()
        reporter.raise(
            .missedCheckIn,
            alerting: recipients,
            locationDeadline: stopwatch.elapsed + policy.locationTimeLimit
        )
    }

    /// Follows the reporter: the missed check-in it raised, and how its alerts are getting on.
    func reporterChanged() {
        if let current = reporter.incident {
            incident = current
            if case .due(let since, _) = phase, current.isOngoing {
                // The missed check-in went.
                phase = .escalated(due: since)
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

    /// Keeps what the next launch needs, or forgets it when nothing is left: no plan, no open missed check-in, and no
    /// alert on its way.
    func save() {
        guard let saved else { return }
        let record = Record(
            plan: plan,
            recipients: recipients,
            phase: phase,
            lastCheckInDate: lastCheckInDate,
            reporter: reporter.record
        )
        guard plan != nil || phase != .idle || !record.reporter.queue.isEmpty else {
            if isSaved {
                saved.remove()
                isSaved = false
                log.debug("Forgot the kept check-ins: nothing is left to do")
            }
            return
        }
        do {
            try saved.save(record)
            if !isSaved {
                isSaved = true
                log.debug("Kept the check-ins for the next launch")
            }
        } catch {
            log.error("Couldn't keep the check-ins for the next launch: \(error)")
        }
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

    /// What the timer keeps between launches.
    struct Record: Sendable, Hashable, Codable {
        var plan: Plan?
        var recipients: [Recipient]
        var phase: Phase
        var lastCheckInDate: Date?
        var reporter: IncidentReporter.Record
    }
}

extension CheckInTimer.Policy {
    /// How the timer's reporter uses locations.
    var locationSettings: IncidentReporter.LocationSettings {
        IncidentReporter.LocationSettings(
            precision: locationPrecision,
            timeLimit: locationTimeLimit,
            maximumAge: maximumLocationAge,
            updateInterval: locationUpdateInterval
        )
    }
}
