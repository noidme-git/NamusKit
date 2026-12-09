import Foundation
import NamusKitCore
import NamusKitPlaces
import Observation

/// The person's SOS: a countdown they can cancel, then an alert with where they are to the people the app chose,
/// newer locations while it's on, and an all-clear when they say they're safe.
///
/// The app keeps its contacts and its way of reaching them: it chooses the ``Recipient``s, and its ``AlertSender``
/// sends each ``SafetyAlert`` in its own words. The SOS looks for the person's location with NamusKitPlaces'
/// `Locator` from the start of the countdown, so the alert usually carries it, and sends each step to each recipient
/// one at a time, in order, trying again whatever doesn't go. Every step shows in ``state``, so nothing fails silently.
///
/// ```swift
/// let locator = Locator(source: SystemLocationSource(log: log), log: log)
/// let sos = SOS(sender: sender, locator: locator, store: settings, log: log)
///
/// try sos.start(alerting: family)   // counts down 5 seconds
/// sos.cancel()                      // a mistake: nothing goes
///
/// try sos.start(alerting: family)
/// // … the countdown ends, and the SOS goes to everyone with the location …
/// sos.stop()                        // safe now: the all-clear goes
/// ```
///
/// Given a store, the SOS keeps what it needs to pick up where it was: an SOS that's on, and alerts still on their
/// way, carry on at the next launch, so a person whose app was closed can still say they're safe. Starting it again
/// while it's on does nothing, so a button pressed twice raises one SOS.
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
            reporter.retry = policy.retry
            log.notice("The SOS policy changed: \(public: policy.logDescription)")
        }
    }

    @ObservationIgnored private let reporter: IncidentReporter
    @ObservationIgnored private let saved: SavedValue<IncidentReporter.Record>?
    @ObservationIgnored private let stopwatch: Stopwatch
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let log: Log
    /// The countdown under way.
    @ObservationIgnored private var countdown: Task<Void, Never>?
    /// The people the SOS under way alerts.
    @ObservationIgnored private var recipients: [Recipient] = []
    /// The latest the SOS under way waits for a location, as a reading of the stopwatch.
    @ObservationIgnored private var locationDeadline: Duration = .zero
    /// Whether something is kept in the store now.
    @ObservationIgnored private var isSaved = false
    @ObservationIgnored private var subscribers: [UInt64: AsyncStream<State>.Continuation] = [:]
    @ObservationIgnored private var lastSubscriberID: UInt64 = 0

    /// Creates an SOS, which picks up the one kept in `store`, if any: an SOS that was on goes on, and alerts on their
    /// way go again.
    ///
    /// - Parameters:
    ///   - sender: The app's way of sending alerts.
    ///   - locator: Finds where the person is. It asks the person for while-in-use access if the app hasn't yet.
    ///   - policy: The countdown, the location's precision, time limit and updates, and the retries.
    ///   - store: Where the SOS keeps what it needs at the next launch; nil keeps nothing.
    ///   - key: The key it keeps it under.
    ///   - clock: The clock that times the countdown, the waits for a location and the retries.
    ///   - now: The date alerts and incidents carry.
    ///   - log: Where the SOS writes each step, under "safety.sos": starts, countdowns, alerts raised, sent, retried
    ///     and given up on, location fallbacks, and every change of state. Recipients and incidents are redacted, and
    ///     no location, name or text is ever written.
    public init(
        sender: any AlertSender,
        locator: Locator,
        policy: Policy = .standard,
        store: (any KeyValueStore)? = nil,
        key: String = "safety.sos",
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        var log = log
        log.category = "safety.sos"
        let saved = store.map { SavedValue<IncidentReporter.Record>(store: $0, key: key) }
        var record: IncidentReporter.Record?
        do {
            record = try saved?.load()
        } catch {
            log.error("Couldn't read the SOS kept from before, so it's forgotten: \(error)")
            saved?.remove()
        }
        let stopwatch = Stopwatch(clock)
        reporter = IncidentReporter(
            record: record,
            sender: sender,
            locator: locator,
            locationSettings: policy.locationSettings,
            retry: policy.retry,
            stopwatch: stopwatch,
            now: now,
            log: log
        )
        self.saved = saved
        self.policy = policy
        self.stopwatch = stopwatch
        self.now = now
        self.log = log
        isSaved = record != nil
        state = Self.state(showing: record?.incident)
        reporter.onChange = { [weak self] in
            self?.reporterChanged()
        }
        if record != nil {
            log.notice("Picked up the SOS kept from before: \(public: state.logName)")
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

    // MARK: What the person does

    /// Starts an SOS for `recipients`: it counts down for the policy's countdown, then goes to each of them with
    /// where the person is.
    ///
    /// The location is looked for from now, so the alert usually carries it. If it isn't found by the policy's time
    /// limit, the SOS goes without it, and the location follows as soon as it's found. While the SOS is on, starting
    /// it again does nothing.
    ///
    /// - Parameter recipients: The people to alert, in the order to show them; repeats count once.
    /// - Throws: ``SafetyError/noRecipients`` when there's no one to alert; the state then says so too.
    public func start(alerting recipients: [Recipient]) throws(SafetyError) {
        guard !state.isOn else {
            log.debug("The SOS is on already: the start does nothing")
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
        locationDeadline = started + policy.locationTimeLimit
        reporter.locationSettings = policy.locationSettings
        reporter.retry = policy.retry
        reporter.prepare()
        log.info("Started the SOS for \(recipients.count) recipient(s), going in \(countdown)")
        set(.countingDown(until: now().addingTimeInterval(countdown.seconds)))
        guard countdown > .zero else {
            countdownEnded()
            return
        }
        self.countdown = Task { [weak self, stopwatch] in
            do {
                try await stopwatch.sleep(until: started + countdown)
            } catch {
                return
            }
            self?.countdownEnded()
        }
    }

    /// Sends the SOS now, as from a Send Now button: the countdown ends at once, and the SOS waits no longer for a
    /// location. It goes with the location it has, if any, and a fresh one follows as soon as it comes. Does nothing
    /// when there's no countdown.
    public func skipCountdown() {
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

    /// The person is safe: ends the SOS, and the all-clear goes to everyone it alerted, in place of the alerts about
    /// it that haven't gone yet. While it counts down, this cancels it instead, and nothing goes.
    public func stop() {
        switch state {
        case .countingDown:
            cancel()
        case .active, .failed(.notDelivered):
            log.info("Stopping the SOS: the person is safe")
            reporter.end()
        case .idle, .ended, .failed(.noRecipients):
            log.debug("No SOS on: the stop does nothing")
        }
    }

    /// Tries again every alert the SOS gave up on after as many failures as its retry policy allows.
    public func retry() {
        let count = reporter.retryGivenUp()
        if count == 0 {
            log.debug("No alert to try again")
        } else {
            log.info("Trying \(count) alert(s) again")
        }
    }

    // MARK: Data wipe

    /// Adds the SOS's step to a data wipe: in the wipe's first phase, it stops the SOS and forgets it, with what's on
    /// its way, without sending anything more. No all-clear goes: erasing an app's data doesn't mean the person is
    /// safe.
    public nonisolated func register(into registry: inout Registry) {
        registry.add(DataWipe.Step("safety.sos", phase: .stop) { [self] in
            await forgetForWipe()
        })
    }

    private func forgetForWipe() {
        countdown?.cancel()
        countdown = nil
        reporter.discard()
        saved?.remove()
        isSaved = false
        log.info("Forgot the SOS for a data wipe, without sending anything more")
        set(.idle)
    }

    // MARK: Steps

    private func countdownEnded() {
        countdown = nil
        guard case .countingDown = state else { return }
        log.info("The SOS countdown ended: raising it")
        reporter.raise(.sos, alerting: recipients, locationDeadline: locationDeadline)
    }

    private func reporterChanged() {
        save()
        // While the SOS counts down, the reporter shows no incident yet, though an earlier one's alerts may be going.
        guard let incident = reporter.incident else { return }
        set(Self.state(showing: incident))
    }

    /// The state that shows `incident`, or idle for none.
    private static func state(showing incident: Incident?) -> State {
        guard let incident else { return .idle }
        guard incident.isOngoing else { return .ended(incident) }
        return incident.hasReachedNobody ? .failed(.notDelivered(incident)) : .active(incident)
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

    /// Keeps what the next launch needs, or forgets it when nothing is left: no SOS on, and no alert on its way.
    private func save() {
        guard let saved else { return }
        let record = reporter.record
        guard record.incident?.isOngoing == true || !record.queue.isEmpty else {
            if isSaved {
                saved.remove()
                isSaved = false
                log.debug("Forgot the kept SOS: nothing is left to send")
            }
            return
        }
        do {
            try saved.save(record)
            if !isSaved {
                isSaved = true
                log.debug("Kept the SOS for the next launch")
            }
        } catch {
            log.error("Couldn't keep the SOS for the next launch: \(error)")
        }
    }
}

extension SOS.Policy {
    /// How the SOS's reporter uses locations.
    var locationSettings: IncidentReporter.LocationSettings {
        IncidentReporter.LocationSettings(
            precision: locationPrecision,
            timeLimit: locationTimeLimit,
            maximumAge: maximumLocationAge,
            updateInterval: locationUpdateInterval
        )
    }
}
