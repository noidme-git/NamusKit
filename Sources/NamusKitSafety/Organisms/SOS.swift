import Foundation
import NamusKitCore
import NamusKitPlaces
import Observation

/// The person's SOS: a countdown they can cancel, then an alert with where they are to the people the app chose,
/// newer locations while it's ongoing, and an all-clear when they say they're safe.
///
/// The app keeps its contacts and its way of reaching them: it chooses the ``Recipient``s, and its ``AlertSender``
/// sends each ``SafetyAlert`` in its own words. The SOS looks for the person's location with NamusKitPlaces'
/// `Locator` from the start of the countdown, so the alert usually carries it, and sends each step to each recipient
/// one at a time, each incident's in order, trying again whatever doesn't go. Every step shows in ``state``.
///
/// ```swift
/// let source = SystemLocationSource(updatesInBackground: true, log: log)
/// let sos = SOS(sender: sender, locator: Locator(source: source, log: log), store: safetyFiles, log: log)
///
/// try sos.start(alerting: family)   // counts down 5 seconds
/// sos.cancel()                      // a mistake: nothing goes
///
/// try sos.start(alerting: family)
/// // … the countdown ends, and the SOS goes to everyone with the location …
/// sos.stop()                        // safe now: the all-clear goes
/// ```
///
/// Given a store, the SOS keeps what it needs to pick up where it was: an SOS that's ongoing, and alerts still on their
/// way, carry on at the next launch, so a person whose app was closed can still say they're safe. Starting it again
/// while it's ongoing does nothing, so a button pressed twice raises one SOS.
///
/// What the SOS kept can't be read before the device's first unlock when its store is protected. Made then, the SOS
/// leaves it as it is and picks it up at ``reload()``, or at the first of its methods called once it can read it. An
/// SOS started meanwhile still goes, but isn't kept, and what was kept is picked up once it's over. What a newer
/// version of the kit kept, as after the app went back to an older version, is never read by this one: it stays as it
/// is, with the same rules, until a version that reads it runs or a data wipe forgets it.
///
/// ## Limits
///
/// The SOS works while the app runs. Once the app is suspended, nothing is sent, tried again or followed until it runs
/// again, so:
///
/// - Return from the ``AlertSender`` only once a server holds the alert, and let the server deliver it: what the
///   sender has accepted goes on without the app.
/// - For newer locations while the phone is locked in a pocket, give the locator a `SystemLocationSource` made with
///   `updatesInBackground: true`, and turn on the location background mode: the app then keeps running while it
///   follows the location, with the system's location indicator showing.
@MainActor
@Observable
public final class SOS {
    /// Where the SOS stands now.
    public private(set) var state: State = .idle

    /// How the SOS goes. A change applies from the next start; a change to its retry policy applies from the next
    /// failure.
    public var policy: Policy {
        didSet {
            guard policy != oldValue else { return }
            reporter.retry = policy.alerts.retry
            log.notice("The SOS policy changed: \(public: policy.logDescription)")
        }
    }

    @ObservationIgnored private let reporter: IncidentReporter
    @ObservationIgnored private var saved: SavedValue<IncidentReporter.Record>?
    @ObservationIgnored private let stopwatch: Stopwatch
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let log: Log
    /// Whether what the SOS kept can't be read, as before the device's first unlock, or by this version at all when a
    /// newer one kept it: until it's read, or a data wipe forgets it, nothing replaces it.
    @ObservationIgnored private var isWaitingForStore = false
    /// The countdown under way.
    @ObservationIgnored private var countdown: TimedStep?
    /// The people the SOS under way alerts.
    @ObservationIgnored private var recipients: [Recipient] = []
    /// The latest the SOS under way waits for a location, as a reading of the stopwatch.
    @ObservationIgnored private var locationDeadline: Duration = .zero
    @ObservationIgnored private var subscribers: [UInt64: AsyncStream<State>.Continuation] = [:]
    @ObservationIgnored private var lastSubscriberID: UInt64 = 0

    /// Creates an SOS, which picks up the one kept in `store`, if any: an SOS that was ongoing goes on, one that was
    /// waiting for a location goes at once, and alerts on their way go again.
    ///
    /// - Parameters:
    ///   - sender: The app's way of sending alerts.
    ///   - locator: Finds where the person is. It asks the person for while-in-use access if the app hasn't yet.
    ///   - policy: The countdown, and how the alerts go: the location's precision, time limit and updates, and the
    ///     retries.
    ///   - store: Where the SOS keeps what it needs at the next launch; nil keeps nothing. What it keeps is personal:
    ///     the people it alerts, by the app's identifiers, and the person's location in the alerts on their way. Give
    ///     it a store that only the app can read, such as a `DiskFileStore` with data protection that's left out of
    ///     backups.
    ///   - path: The file it keeps it in, within `store`; "sos" by default.
    ///   - clock: The clock that times the countdown, the waits for a location and the retries.
    ///   - now: The date alerts and incidents carry.
    ///   - log: Where the SOS writes each step, under "safety.sos": starts, countdowns, alerts raised, sent, retried
    ///     and given up on, location fallbacks, and every change of state. Recipients and incidents are redacted, and
    ///     no location, name or text is ever written.
    public init(
        sender: any AlertSender,
        locator: Locator,
        policy: Policy = .standard,
        store: (any FileStore)? = nil,
        path: String = "sos",
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        var log = log
        log.category = "safety.sos"
        var saved = store.map { SavedValue<IncidentReporter.Record>(store: $0, path: path, name: "SOS", log: log) }
        let loaded = saved?.load()
        let record: IncidentReporter.Record? = if case .value(let record) = loaded { record } else { nil }
        let stopwatch = Stopwatch(clock)
        reporter = IncidentReporter(
            record: record,
            sender: sender,
            locator: locator,
            locationSettings: policy.alerts.locationSettings,
            retry: policy.alerts.retry,
            stopwatch: stopwatch,
            now: now,
            log: log
        )
        self.saved = saved
        self.policy = policy
        self.stopwatch = stopwatch
        self.now = now
        self.log = log
        state = Self.state(showing: record?.incident)
        reporter.onChange = { [weak self] in
            self?.reporterChanged()
        }
        if record != nil {
            log.notice("Picked up the SOS kept from before: \(public: state.logName)")
        }
        switch loaded {
        case .unavailable?, .newerForm?:
            isWaitingForStore = true
            log.warning("The SOS kept from before can't be read yet: it stays as it is until it can")
        case .nothing?, .value?, nil:
            break
        }
        reporter.resume()
    }

    isolated deinit {
        countdown?.cancel()
        reporter.stop()
        for continuation in subscribers.values {
            continuation.finish()
        }
    }

    /// The present state, and then every change to it, in order: each step of the countdown, the SOS and its alerts.
    ///
    /// Each call makes a stream of its own, which ends when the task iterating it is cancelled or the SOS is released.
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

    /// Reads the SOS kept from before, if it couldn't be read when the SOS was made, as before the device's first
    /// unlock after a restart, and picks it up: an SOS that was ongoing shows and goes on, and alerts on their way go
    /// again. Does nothing once it's been read, and while an SOS started meanwhile is under way: that one is over once
    /// its alerts have gone, and the SOS then reads again on its own.
    ///
    /// Every method of the SOS reads it first, so call this when the app can read protected files again, such as when
    /// protected data becomes available, to show an ongoing SOS without waiting for the person.
    public func reload() {
        guard isWaitingForStore, var saved else { return }
        guard countdown == nil, reporter.isIdle else {
            log.debug("An SOS is under way: the one kept from before is picked up once it's over")
            return
        }
        let loaded = saved.load()
        self.saved = saved
        switch loaded {
        case .unavailable, .newerForm:
            log.debug("The SOS kept from before still can't be read")
            return
        case .nothing:
            log.notice("Read what the SOS kept from before: nothing")
        case .value(let record):
            reporter.restore(record)
            set(Self.state(showing: record.incident))
            log.notice("Picked up the SOS kept from before: \(public: state.logName)")
            reporter.resume()
        }
        isWaitingForStore = false
    }

    // MARK: What the person does

    /// Starts an SOS for `recipients`: it counts down for the policy's countdown, then goes to each of them with
    /// where the person is.
    ///
    /// The location is looked for from now, so the alert usually carries it. If it isn't found by the policy's time
    /// limit, the SOS goes without it, and the location follows as soon as it's found. While the SOS is ongoing,
    /// starting it again does nothing.
    ///
    /// - Parameter recipients: The people to alert, in the order to show them; repeats count once.
    /// - Throws: ``SafetyError/noRecipients`` when there's no one to alert; the state then says so too.
    public func start(alerting recipients: [Recipient]) throws(SafetyError) {
        reload()
        guard !state.isOngoing else {
            log.debug("The SOS is ongoing already: the start does nothing")
            return
        }
        let recipients = recipients.withoutRepeats
        guard !recipients.isEmpty else {
            log.warning("Didn't start the SOS: there's no one to alert")
            set(.failed(.noRecipients))
            throw .noRecipients
        }
        self.recipients = recipients
        let started = stopwatch.elapsed
        let countdown = max(policy.countdown, .zero)
        locationDeadline = started + policy.alerts.locationTimeLimit
        reporter.locationSettings = policy.alerts.locationSettings
        reporter.retry = policy.alerts.retry
        reporter.prepare()
        log.info("Started the SOS for \(recipients.count) recipient(s), going in \(countdown)")
        if isWaitingForStore {
            log.warning("The SOS kept from before can't be read yet: this one goes, but isn't kept")
        }
        set(.countingDown(until: now().addingTimeInterval(countdown.timeInterval)))
        guard countdown > .zero else {
            countdownEnded()
            return
        }
        self.countdown = TimedStep(at: started + countdown, on: stopwatch) { [weak self] in
            self?.countdownEnded()
        }
    }

    /// Sends the SOS now, as from a Send Now button: the countdown ends at once, and the SOS waits no longer for a
    /// location. It goes with the location it has, if any, and a fresh one follows as soon as it comes. Does nothing
    /// when there's no countdown.
    public func skipCountdown() {
        reload()
        guard case .countingDown = state else {
            log.debug("No SOS counting down: the skip does nothing")
            return
        }
        log.info("Sending the SOS now, without waiting any longer")
        locationDeadline = stopwatch.elapsed
        if let countdown {
            countdown.cancel()
            countdownEnded()
        } else {
            reporter.raiseWithoutWaiting()
        }
    }

    /// Cancels the SOS while it counts down, or waits for a location after: nothing goes. Does nothing once it has
    /// gone: ``stop()`` ends it then.
    public func cancel() {
        reload()
        guard case .countingDown = state else {
            log.debug("No SOS counting down: the cancel does nothing")
            return
        }
        countdown?.cancel()
        countdown = nil
        reporter.cancel()
        log.info("Cancelled the SOS before it went")
        set(.idle)
    }

    /// The person is safe: ends the SOS, and the all-clear goes to everyone it alerted, after the SOS and in place of
    /// the location updates that haven't gone yet. While it counts down, this cancels it instead, and nothing goes.
    public func stop() {
        reload()
        switch state {
        case .countingDown:
            cancel()
        case .active, .failed(.notSent):
            log.info("Stopping the SOS: the person is safe")
            reporter.end()
        case .idle, .ended, .failed(.noRecipients):
            log.debug("No SOS ongoing: the stop does nothing")
        }
    }

    /// Tries again now every alert of the SOS that's waiting to be tried again, or that it gave up on after as many
    /// failures as its retry policy allows, as from a Try Again button.
    public func retry() {
        reload()
        let count = reporter.retryNow()
        if count == 0 {
            log.debug("No alert to try again")
        } else {
            log.info("Trying \(count) alert(s) again now")
        }
    }

    // MARK: Data wipe

    /// Adds the SOS's step to a data wipe: in the wipe's first phase, it stops the SOS and forgets it, with what's on
    /// its way, without sending anything more. No all-clear goes: erasing an app's data doesn't mean the person is
    /// safe.
    public nonisolated func register(into registry: inout Registry) {
        registry.add(DataWipe.Step("safety.sos", phase: .stop) { [self] in
            try await forgetForWipe()
        })
    }

    private func forgetForWipe() throws {
        countdown?.cancel()
        countdown = nil
        reporter.discard()
        set(.idle)
        do {
            try saved?.forget()
        } catch {
            log.error("Couldn't forget the kept SOS for a data wipe: \(error)")
            throw error
        }
        isWaitingForStore = false
        log.info("Forgot the SOS for a data wipe, without sending anything more")
    }

    // MARK: Steps

    private func countdownEnded() {
        countdown = nil
        guard case .countingDown = state else { return }
        log.info("The SOS countdown ended: raising it")
        reporter.raise(.sos, alerting: recipients, locationDeadline: locationDeadline)
    }

    private func reporterChanged() {
        saved?.keep(Self.isWorthKeeping(reporter.record) ? reporter.record : nil)
        // While the SOS counts down, the reporter shows no incident yet, though an earlier one's alerts may be going.
        if let incident = reporter.incident {
            set(Self.state(showing: incident))
        }
        // An SOS that went while what was kept couldn't be read is over: the one kept is picked up now, if it can be.
        if isWaitingForStore, countdown == nil, reporter.isIdle {
            reload()
        }
    }

    /// Whether `record` holds anything for the next launch: an SOS ongoing or about to go, or an alert on its way.
    private static func isWorthKeeping(_ record: IncidentReporter.Record) -> Bool {
        record.incident?.isOngoing == true || record.pending != nil || !record.queue.isEmpty
    }

    /// The state that shows `incident`, or idle for none.
    private static func state(showing incident: Incident?) -> State {
        guard let incident else { return .idle }
        guard incident.isOngoing else { return .ended(incident) }
        return incident.hasFailedEveryone ? .failed(.notSent(incident)) : .active(incident)
    }

    private func set(_ newState: State) {
        guard newState != state else { return }
        if newState.logName != state.logName {
            log.debug("The SOS went from \(public: state.logName) to \(public: newState.logName)")
        }
        state = newState
        for continuation in subscribers.values {
            continuation.yield(newState)
        }
    }
}
