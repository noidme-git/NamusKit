import Foundation
import NamusKitCore
import NamusKitNotifications
import NamusKitPlaces
import Observation

/// Scheduled "I'm safe" check-ins: when the person misses one, and the grace period runs out too, the people the app
/// chose are told, with where the person is.
///
/// The app chooses the plan and the ``Recipient``s, and its ``AlertSender`` sends each ``SafetyAlert``. The timer
/// moves through ``state`` as check-ins fall due and the person checks in, snoozes or misses one. A missed check-in
/// raises an ``Incident`` of its own, which stays open until the person checks in, and then the all-clear goes.
///
/// ```swift
/// let checkIns = CheckInTimer(
///     sender: sender,
///     locations: SystemLocationSource(),
///     prompts: CheckInTimer.Prompts(reminders: reminders, due: timeToCheckIn, warning: lastChance),
///     store: settings,
///     log: log
/// )
/// try checkIns.start(CheckInTimer.Plan(schedule: .every(.seconds(2 * 3600))), alerting: family)
/// checkIns.checkIn()                         // "I'm safe": the next one is due in 2 hours
/// try checkIns.snooze(for: .seconds(600))    // not now: ask again in 10 minutes
/// ```
///
/// The timer runs while the app does. Given ``Prompts``, it schedules local notifications ahead of time, so the person
/// is asked to check in even while the app isn't running. Given a store, it keeps its plan and where it stands, and
/// picks up at the next launch: a check-in that fell due, or ran out of grace, while the app wasn't running is caught
/// up at once.
@MainActor
@Observable
public final class CheckInTimer {
    /// Where the check-ins stand now.
    public private(set) var state: State = .idle
    /// The plan running, or nil while none is. A plan that ends, or is stopped, leaves a missed check-in open until the
    /// person checks in.
    public private(set) var plan: Plan?
    /// The people a missed check-in goes to.
    public private(set) var recipients: [Recipient] = []
    /// When the person last checked in, or nil before they have.
    public private(set) var lastCheckInDate: Date?
    /// The latest missed check-in, open or ended, while the timer remembers it: how its alerts and its all-clear are
    /// getting on. Nil before any.
    public private(set) var incident: Incident?

    /// How a missed check-in goes. A change applies from the next one; a change to its retry policy applies from the
    /// next failure.
    public var policy: Policy {
        didSet {
            guard policy != oldValue else { return }
            reporter.retry = policy.retry
            log.notice("The check-in policy changed: \(public: policy.logDescription)")
        }
    }

    @ObservationIgnored private let reporter: IncidentReporter
    @ObservationIgnored private let prompts: Prompts?
    @ObservationIgnored private let saved: SavedValue<Record>?
    @ObservationIgnored private let stopwatch: Stopwatch
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private let log: Log
    /// Where the timer stands, with the due date a missed check-in was for.
    @ObservationIgnored private var phase = Phase.idle
    /// Waits for the next step: a check-in falling due, or its grace running out.
    @ObservationIgnored private var timer: Task<Void, Never>?
    /// The prompts' latest change, which the next waits for, so they reach the notifier in order.
    @ObservationIgnored private var promptChange: Task<Void, Never>?
    /// The prompts scheduled now, as the identifiers and dates they were scheduled with.
    @ObservationIgnored private var scheduledPrompts: [String: Date] = [:]
    /// Whether something is kept in the store now.
    @ObservationIgnored private var isSaved = false
    @ObservationIgnored private var subscribers: [UInt64: AsyncStream<State>.Continuation] = [:]
    @ObservationIgnored private var lastSubscriberID: UInt64 = 0

    /// Creates a check-in timer, which picks up the plan kept in `store`, if any.
    ///
    /// - Parameters:
    ///   - sender: The app's way of sending alerts.
    ///   - locations: Where the device's location comes from.
    ///   - policy: How a missed check-in goes: its location's time limit and updates, and the retries.
    ///   - prompts: The notifications that ask the person to check in; nil for none.
    ///   - store: Where the timer keeps its plan and where it stands, for the next launch; nil keeps nothing.
    ///   - key: The key it keeps them under.
    ///   - clock: The clock that times check-ins, grace periods, waits for a location and retries.
    ///   - now: The date check-ins fall due by, and alerts and incidents carry.
    ///   - calendar: The calendar and time zone a ``Schedule/calendar(matching:)`` schedule follows.
    ///   - log: Where the timer writes each step, under "safety.check-ins": plans started and stopped, check-ins
    ///     falling due, made, snoozed and missed, alerts raised, sent, retried and given up on, and prompts. Recipients
    ///     and incidents are redacted, and no date, location, name or text is ever written.
    public init(
        sender: any AlertSender,
        locations: any LocationSource,
        policy: Policy = .standard,
        prompts: Prompts? = nil,
        store: (any KeyValueStore)? = nil,
        key: String = "safety.check-ins",
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        calendar: Calendar = .current,
        log: Log = .disabled
    ) {
        var log = log
        log.category = "safety.check-ins"
        let saved = store.map { SavedValue<Record>(store: $0, key: key) }
        var record: Record?
        do {
            record = try saved?.load()
        } catch {
            log.error("Couldn't read the check-ins kept from before, so they're forgotten: \(error)")
            saved?.remove()
        }
        let stopwatch = Stopwatch(clock)
        reporter = IncidentReporter(
            record: record?.reporter,
            sender: sender,
            locations: locations,
            locationSettings: policy.locationSettings,
            retry: policy.retry,
            stopwatch: stopwatch,
            now: now,
            log: log
        )
        self.policy = policy
        self.prompts = prompts
        self.saved = saved
        self.stopwatch = stopwatch
        self.now = now
        self.calendar = calendar
        self.log = log
        if let record {
            plan = record.plan
            recipients = record.recipients
            lastCheckInDate = record.lastCheckInDate
            phase = record.phase
            incident = record.reporter.incident
            isSaved = true
            log.notice("Picked up the check-ins kept from before: \(public: record.phase.logName)")
        }
        state = currentState
        reporter.onChange = { [weak self] in
            self?.reporterChanged()
        }
        reporter.resume()
        armTimer()
        if record != nil {
            updatePrompts()
        }
    }

    isolated deinit {
        timer?.cancel()
        reporter.stop()
        for continuation in subscribers.values {
            continuation.finish()
        }
    }

    /// The present state, and then every change to it, in order.
    ///
    /// Each call makes a stream of its own, which ends when the task iterating it is cancelled or the timer is
    /// released.
    public func updates() -> AsyncStream<State> {
        let (stream, continuation) = AsyncStream.makeStream(of: State.self)
        lastSubscriberID &+= 1
        let id = lastSubscriberID
        subscribers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in
                self?.subscribers[id] = nil
            }
        }
        continuation.yield(state)
        return stream
    }

    // MARK: What the person does

    /// Starts check-ins on `plan`, replacing the plan running: the first falls due as the plan's schedule says.
    ///
    /// - Parameters:
    ///   - plan: When check-ins fall due, and how long a missed one waits.
    ///   - recipients: The people a missed check-in goes to; repeats count once.
    /// - Throws: ``SafetyError/noRecipients`` when there's no one to tell, ``SafetyError/invalidDuration`` or
    ///   ``SafetyError/invalidSchedule`` for a plan that can't run, and ``SafetyError/alreadyEscalated`` while a missed
    ///   check-in is open: check in first.
    public func start(_ plan: Plan, alerting recipients: [Recipient]) throws(SafetyError) {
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
        log.info(
            "Started check-ins for \(recipients.count) recipient(s), \(public: plan.logDescription): the first is due in \(Duration.seconds(due.timeIntervalSince(date)))"
        )
        move(to: .waiting(due: due))
    }

    /// The person is safe: answers the check-in due, or the next one when it's near enough, as the plan says.
    ///
    /// After a missed check-in went to the recipients, the all-clear goes to them. A check-in too early to count, on a
    /// calendar schedule, is noted in ``lastCheckInDate`` and changes nothing else. Does nothing while no check-ins
    /// are running.
    public func checkIn() {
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
    ///   check-ins are running, and ``SafetyError/alreadyEscalated`` once the missed check-in has gone.
    public func snooze(for duration: Duration) throws(SafetyError) {
        guard duration > .zero else {
            log.warning("Didn't snooze the check-in: the time isn't positive")
            throw .invalidDuration
        }
        switch phase {
        case .idle:
            log.warning("Didn't snooze: no check-ins are running")
            throw .notRunning
        case .escalated:
            log.warning("Didn't snooze: the missed check-in has gone")
            throw .alreadyEscalated
        case .waiting(let due):
            log.info("Snoozed the next check-in for \(duration)")
            move(to: .waiting(due: due.addingTimeInterval(duration.seconds)))
        case .due:
            reporter.cancel()
            log.info("Snoozed the check-in due for \(duration)")
            move(to: .waiting(due: now().addingTimeInterval(duration.seconds)))
        }
    }

    /// Stops the check-ins: none falls due any more. A missed check-in that went stays open until the person checks
    /// in, which sends the all-clear.
    public func stop() {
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

    /// Tries again every alert the timer gave up on after as many failures as its retry policy allows.
    public func retry() {
        let count = reporter.retryGivenUp()
        if count == 0 {
            log.debug("No alert to try again")
        } else {
            log.info("Trying \(count) alert(s) again")
        }
    }

    // MARK: Data wipe

    /// Adds the timer's step to a data wipe: in the wipe's first phase, it stops the check-ins and forgets them, with
    /// their prompts and what's on its way, without sending anything more. No all-clear goes: erasing an app's data
    /// doesn't mean the person is safe.
    public nonisolated func register(into registry: inout Registry) {
        registry.add(DataWipe.Step("safety.check-ins", phase: .stop) { [self] in
            await forgetForWipe()
        })
    }

    private func forgetForWipe() async {
        timer?.cancel()
        timer = nil
        reporter.discard()
        plan = nil
        recipients = []
        lastCheckInDate = nil
        incident = nil
        phase = .idle
        saved?.remove()
        isSaved = false
        publishState()
        updatePrompts()
        await promptChange?.value
        log.info("Forgot the check-ins for a data wipe, without sending anything more")
    }

    // MARK: Steps

    /// Moves to the check-in after the one due at `due`, or ends the plan when there's none.
    private func advance(afterCheckInAt date: Date, answering due: Date) {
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

    private func move(to newPhase: Phase) {
        phase = newPhase
        armTimer()
        updatePrompts()
        save()
        publishState()
    }

    private func armTimer() {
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
        timer = Task { [weak self, stopwatch] in
            do {
                try await stopwatch.sleep(for: wait)
            } catch {
                return
            }
            self?.timerFired()
        }
    }

    private func timerFired() {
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

    private func escalate() {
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

    private func reporterChanged() {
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

    // MARK: State

    private var currentState: State {
        switch phase {
        case .idle: .idle
        case .waiting(let due): .waiting(due: due)
        case .due(let since, let escalatesAt): .due(since: since, escalatesAt: escalatesAt)
        case .escalated: incident.map(State.escalated) ?? .idle
        }
    }

    private func publishState() {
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
    private func save() {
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

    // MARK: Prompts

    /// Schedules the prompts for the check-in waiting, or removes them when none is.
    private func updatePrompts() {
        guard let prompts else { return }
        var wanted: [String: (content: NotificationContent, date: Date)] = [:]
        switch phase {
        case .waiting(let due):
            wanted[Prompts.dueID] = (prompts.due, due)
            if let warning = prompts.warning, let plan {
                let escalatesAt = due.addingTimeInterval(plan.gracePeriod.seconds)
                wanted[Prompts.warningID] = (warning, max(due, escalatesAt.addingTimeInterval(-prompts.warningLead.seconds)))
            }
        case .due:
            // The prompts scheduled while it waited show now, or have shown.
            return
        case .idle, .escalated:
            break
        }
        let scheduled = scheduledPrompts
        let removed = scheduled.keys.filter { wanted[$0] == nil }
        let changed = wanted.filter { scheduled[$0.key] != $0.value.date }
        guard !removed.isEmpty || !changed.isEmpty else { return }
        scheduledPrompts = wanted.mapValues(\.date)
        let previous = promptChange
        let reminders = prompts.reminders
        let log = log
        promptChange = Task {
            await previous?.value
            if !removed.isEmpty {
                await reminders.remove(removed.sorted())
                log.debug("Removed \(removed.count) check-in prompt(s)")
            }
            for (id, prompt) in changed.sorted(by: { $0.key < $1.key }) {
                do {
                    try await reminders.schedule(prompt.content, id: id, trigger: .date(prompt.date))
                    log.debug("Scheduled a check-in prompt")
                } catch {
                    log.warning("Couldn't schedule a check-in prompt, so the person may not be asked: \(error)")
                }
            }
        }
    }
}

extension CheckInTimer {
    /// The notifications that ask the person to check in, scheduled ahead of time so they show while the app isn't
    /// running.
    ///
    /// Give them a category whose actions check in and snooze, and route those actions to ``CheckInTimer/checkIn()``
    /// and ``CheckInTimer/snooze(for:)``. Keep the actions' default, which needs the device unlocked, so whoever holds
    /// a locked phone can't say the person is safe.
    public struct Prompts: Sendable {
        /// Where the prompts are scheduled.
        public var reminders: ReminderSchedule
        /// Shown when a check-in falls due.
        public var due: NotificationContent
        /// Shown a little before a missed check-in goes to the recipients, as a last chance; nil for none.
        public var warning: NotificationContent?
        /// How long before a missed check-in goes the warning shows; it never shows before the check-in falls due.
        public var warningLead: Duration

        /// Creates prompts.
        ///
        /// - Parameters:
        ///   - reminders: Where the prompts are scheduled.
        ///   - due: Shown when a check-in falls due.
        ///   - warning: Shown a little before a missed check-in goes; nil for none.
        ///   - warningLead: How long before it goes the warning shows; 5 minutes by default.
        public init(
            reminders: ReminderSchedule,
            due: NotificationContent,
            warning: NotificationContent? = nil,
            warningLead: Duration = .seconds(5 * 60)
        ) {
            self.reminders = reminders
            self.due = due
            self.warning = warning
            self.warningLead = warningLead
        }

        /// The reminder identifier of the prompt shown when a check-in falls due.
        static let dueID = "check-in.due"
        /// The reminder identifier of the last-chance warning.
        static let warningID = "check-in.warning"
    }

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
            timeLimit: locationTimeLimit,
            maximumAge: maximumLocationAge,
            updateInterval: locationUpdateInterval
        )
    }
}
