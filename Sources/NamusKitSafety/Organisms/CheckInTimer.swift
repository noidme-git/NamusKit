import Foundation
import NamusKitCore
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
///     locator: Locator(source: SystemLocationSource(log: log), log: log),
///     prompts: CheckInTimer.Prompts(reminders: reminders, due: timeToCheckIn, warning: lastChance),
///     escalations: serverEscalations,
///     store: safetyFiles,
///     log: log
/// )
/// try checkIns.start(CheckInTimer.Plan(schedule: .every(.seconds(2 * 3600))), alerting: family)
/// checkIns.checkIn()                         // "I'm safe": the next one is due in 2 hours
/// try checkIns.snooze(for: .seconds(600))    // not now: ask again in 10 minutes
/// ```
///
/// Given ``Prompts``, it schedules local notifications ahead of time, so the person is asked to check in even while
/// the app isn't running. Given a store, it keeps its plan and where it stands, and picks up at the next launch.
///
/// ## Limits
///
/// The timer runs while the app does. While the app is suspended or closed, no check-in falls due, no missed check-in
/// goes to the recipients, and no alert is tried again: a check-in missed meanwhile is caught up only when the app runs
/// again. The prompts still show, as the system shows them on its own, but a missed check-in happens to exactly the
/// person who can't open the app. For a check-in the recipients can rely on, give the timer an
/// ``EscalationScheduler``: it hands each missed check-in to the app's server ahead of time, which sends it unless the
/// person checks in first.
@MainActor
@Observable
public final class CheckInTimer {
    /// Where the check-ins stand now.
    public internal(set) var state: State = .idle
    /// The plan running, or nil while none is. A plan that ends, or is stopped, leaves a missed check-in open until the
    /// person checks in.
    public internal(set) var plan: Plan?
    /// The people a missed check-in goes to.
    public internal(set) var recipients: [Recipient] = []
    /// When the person last checked in, or nil before they have.
    public internal(set) var lastCheckInDate: Date?
    /// The latest missed check-in, open or ended, while the timer remembers it: how its alerts and its all-clear are
    /// getting on. Nil before any.
    public internal(set) var incident: Incident?

    /// How a missed check-in goes. A change applies from the next one; a change to its retry policy applies from the
    /// next failure.
    public var policy: AlertPolicy {
        didSet {
            guard policy != oldValue else { return }
            reporter.retry = policy.retry
            log.notice("The check-in policy changed: \(public: policy.logDescription)")
            updateEscalation()
        }
    }

    @ObservationIgnored let reporter: IncidentReporter
    @ObservationIgnored let prompts: Prompts?
    @ObservationIgnored let escalations: (any EscalationScheduler)?
    @ObservationIgnored var saved: SavedValue<Record>?
    @ObservationIgnored let path: String
    @ObservationIgnored let stopwatch: Stopwatch
    @ObservationIgnored let now: @Sendable () -> Date
    @ObservationIgnored let calendar: Calendar
    @ObservationIgnored let log: Log
    /// Where the timer stands, with the due date a missed check-in was for.
    @ObservationIgnored var phase = Phase.idle
    /// The identifiers the next missed check-in goes with.
    @ObservationIgnored var nextMissedCheckIn = MissedCheckInIDs()
    /// Waits for the next step: a check-in falling due, or its grace running out.
    @ObservationIgnored var timer: TimedStep?
    /// The prompts' latest change, which the next waits for, so they reach the notifier in order.
    @ObservationIgnored var promptChange: Task<Void, Never>?
    /// The prompts that may be scheduled now, by identifier, with the dates they were scheduled for. At launch it holds
    /// both of the timer's, for no date, as a run before may have left them.
    @ObservationIgnored var scheduledPrompts: [String: Date] = [:]
    /// The missed check-in the escalation scheduler should hold, or nil for none.
    @ObservationIgnored var escalationTarget: Escalation?
    /// The missed check-in the escalation scheduler holds, as far as the timer knows, or nil for none.
    @ObservationIgnored var scheduledEscalation: Escalation?
    /// Brings the escalation scheduler to the target.
    @ObservationIgnored var escalationSync: Task<Void, Never>?
    @ObservationIgnored var subscribers: [UInt64: AsyncStream<State>.Continuation] = [:]
    @ObservationIgnored var lastSubscriberID: UInt64 = 0

    /// Creates a check-in timer, which picks up the plan kept in `store`, if any.
    ///
    /// - Parameters:
    ///   - sender: The app's way of sending alerts.
    ///   - locator: Finds where the person is. It asks the person for while-in-use access if the app hasn't yet.
    ///   - policy: How a missed check-in goes: its location's time limit, and the retries. No newer locations follow it
    ///     by default, as a missed check-in is often a forgotten one.
    ///   - prompts: The notifications that ask the person to check in; nil for none.
    ///   - escalations: Sends each missed check-in from outside the app if the app can't, such as from the app's
    ///     server; nil for none. See ``EscalationScheduler``.
    ///   - store: Where the timer keeps its plan and where it stands, for the next launch; nil keeps nothing. What it
    ///     keeps is personal: when the person checks in, the people a missed check-in goes to, by the app's
    ///     identifiers, and the person's location in alerts on their way. Give it a store that only the app can read,
    ///     such as a `DiskFileStore` with data protection that's left out of backups.
    ///   - path: The file it keeps them in, within `store`, and the start of its prompts' identifiers, "<path>.due" and
    ///     "<path>.warning"; "check-ins" by default. Give each timer a path of its own, so timers keep their prompts
    ///     apart.
    ///   - clock: The clock that times check-ins, grace periods, waits for a location and retries.
    ///   - now: The date check-ins fall due by, and alerts and incidents carry.
    ///   - calendar: The calendar and time zone a ``Schedule/calendar(matching:)`` schedule follows. The default
    ///     follows the device's, so check-ins at 9:00 stay at 9:00 in a new time zone.
    ///   - log: Where the timer writes each step, under "safety.check-ins": plans started and stopped, check-ins
    ///     falling due, made, snoozed and missed, alerts raised, sent, retried and given up on, missed check-ins handed
    ///     to the escalation scheduler, and prompts. Recipients and incidents are redacted, and no date, time of day,
    ///     location, name or text is ever written: of a plan, only its kind and grace period.
    public init(
        sender: any AlertSender,
        locator: Locator,
        policy: AlertPolicy = AlertPolicy(locationUpdateInterval: nil),
        prompts: Prompts? = nil,
        escalations: (any EscalationScheduler)? = nil,
        store: (any FileStore)? = nil,
        path: String = "check-ins",
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        calendar: Calendar = .autoupdatingCurrent,
        log: Log = .disabled
    ) {
        var log = log
        log.category = "safety.check-ins"
        var saved = store.map { SavedValue<Record>(store: $0, path: path, name: "check-ins", log: log) }
        let record = saved?.loadKept()
        let stopwatch = Stopwatch(clock)
        reporter = IncidentReporter(
            record: record?.reporter,
            sender: sender,
            locator: locator,
            locationSettings: policy.locationSettings,
            retry: policy.retry,
            stopwatch: stopwatch,
            now: now,
            log: log
        )
        self.policy = policy
        self.prompts = prompts
        self.escalations = escalations
        self.saved = saved
        self.path = path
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
            nextMissedCheckIn = record.nextMissedCheckIn
            scheduledEscalation = record.scheduledEscalation
            escalationTarget = record.scheduledEscalation
            log.notice("Picked up the check-ins kept from before: \(public: record.phase.logName)")
        }
        scheduledPrompts = [promptIDs.due: .distantPast, promptIDs.warning: .distantPast]
        state = currentState
        reporter.onChange = { [weak self] in
            self?.reporterChanged()
        }
        reporter.resume()
        armTimer()
        updatePrompts()
        updateEscalation()
    }

    isolated deinit {
        timer?.cancel()
        escalationSync?.cancel()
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
        log.info("Started check-ins for \(recipients.count) recipient(s), \(public: plan.logDescription)")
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
            log.info("Snoozed the next check-in")
            move(to: .waiting(due: due.addingTimeInterval(duration.seconds)))
        case .due:
            reporter.cancel()
            log.info("Snoozed the check-in due")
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

    /// Tries again now every alert of the timer's that's waiting to be tried again, or that it gave up on after as
    /// many failures as its retry policy allows, as from a Try Again button.
    public func retry() {
        let count = reporter.retryNow()
        if count == 0 {
            log.debug("No alert to try again")
        } else {
            log.info("Trying \(count) alert(s) again now")
        }
    }
}
