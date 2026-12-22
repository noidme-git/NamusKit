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
/// Each change returns at once and reaches the prompts and the escalation scheduler in the background.
///
/// ## Limits
///
/// The timer runs while the app does. While the app is suspended or closed, no check-in falls due, no missed check-in
/// goes to the recipients, and no alert is tried again: a check-in missed meanwhile is caught up only when the app runs
/// again. The prompts still show, as the system shows them on its own, but a missed check-in happens to exactly the
/// person who can't open the app. For a check-in the recipients can rely on, give the timer an
/// ``EscalationScheduler``: it hands each missed check-in to the app's server ahead of time, which sends it unless the
/// person checks in first.
///
/// A change made just before the app is suspended reaches the scheduler only if the app keeps running until it does:
/// from a notification's action or an App Intent, wait for ``waitForHandOff(timeLimit:)``, as ``CheckInActions``
/// does; in the foreground, the app asks the system for a little time in the background around the same wait.
///
/// Make the timer once the device has been unlocked since it started, or give it a store it can read before then:
/// what it kept can't be read before the first unlock when its store is protected. The timer then leaves the prompts,
/// the escalation scheduler and what it kept as they are, turns down ``start(_:alerting:)`` and ``snooze(for:)`` with
/// ``SafetyError/storeUnavailable``, and picks the check-ins up at ``reload()``, or at the first of its methods called
/// once it can read them. What a newer version of the kit kept, as after the app went back to an older version, is
/// never read by this one: the timer leaves it all the same, and turns the same changes down with
/// ``SafetyError/storeFromNewerVersion`` until a version that reads it runs. A data wipe forgets it unread, unless the
/// timer has an escalation scheduler, which may hold a missed check-in it names: then the wipe's step fails with the
/// same error until that version runs.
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
    @ObservationIgnored let randomUnit: @Sendable () -> Double
    @ObservationIgnored let log: Log
    /// Why what the timer kept can't be read, as the error a change is turned down with: before the device's first
    /// unlock, or by this version at all when a newer one kept it; nil once it's been read. Until then, the timer
    /// changes nothing it kept, nor its prompts or the escalation scheduler.
    @ObservationIgnored var unreadableStore: SafetyError?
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
    /// What the escalation scheduler may hold, as far as the timer knows.
    @ObservationIgnored var heldEscalations = HeldEscalations()
    /// Where the work of bringing the escalation scheduler to the target stands.
    @ObservationIgnored var escalationSync = EscalationSync.idle
    /// How many calls to the escalation scheduler have failed in a row.
    @ObservationIgnored var escalationFailures = 0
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
    public convenience init(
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
        self.init(
            sender: sender,
            locator: locator,
            policy: policy,
            prompts: prompts,
            escalations: escalations,
            store: store,
            path: path,
            clock: clock,
            now: now,
            calendar: calendar,
            randomUnit: { Double.random(in: 0..<1) },
            log: log
        )
    }

    /// Creates a check-in timer whose retries' jitter comes from `randomUnit`, for tests.
    init(
        sender: any AlertSender,
        locator: Locator,
        policy: AlertPolicy,
        prompts: Prompts?,
        escalations: (any EscalationScheduler)?,
        store: (any FileStore)?,
        path: String,
        clock: some Clock<Duration>,
        now: @escaping @Sendable () -> Date,
        calendar: Calendar,
        randomUnit: @escaping @Sendable () -> Double,
        log: Log
    ) {
        var log = log
        log.category = "safety.check-ins"
        var saved = store.map { SavedValue<Record>(store: $0, path: path, name: "check-ins", log: log) }
        let loaded = saved?.load()
        let record: Record? = if case .value(let record) = loaded { record } else { nil }
        let stopwatch = Stopwatch(clock)
        reporter = IncidentReporter(
            record: record?.reporter,
            sender: sender,
            locator: locator,
            locationSettings: policy.locationSettings,
            retry: policy.retry,
            stopwatch: stopwatch,
            now: now,
            randomUnit: randomUnit,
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
        self.randomUnit = randomUnit
        self.log = log
        reporter.onChange = { [weak self] in
            self?.reporterChanged()
        }
        if let loaded, let unreadable = Self.storeError(for: loaded) {
            unreadableStore = unreadable
            log.warning("The check-ins kept from before can't be read yet: nothing changes until they can")
            return
        }
        if let record {
            pickUp(record)
        }
        takeUp()
    }

    isolated deinit {
        timer?.cancel()
        if case .waitingToRetry(let retry) = escalationSync {
            retry.cancel()
        }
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
}
