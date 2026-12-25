import Foundation
import NamusKitCore

/// Shares where the person is, live, for a set time: a location as they move, through a sender the app provides.
///
/// ```swift
/// let share = LocationShare(
///     duration: .seconds(60 * 60),
///     precision: .exact,
///     source: SystemLocationSource(log: log),
///     sender: ChatLocationSender(chat: chat),
///     log: log
/// )
/// try await share.start()   // returns once the first location has gone
/// …
/// await share.stop()        // or let it run out
/// ```
///
/// A share follows the device's location from ``start()`` and hands its sender an ``Update`` for the first location,
/// then one each time the person moves, as its ``Policy`` paces them, and one when it ends. It never sends over a
/// network itself. Every location is coarsened to the share's ``precision`` first, a district's by default, and a
/// coarse share stays in its cell while the person is near its edge, so the cell edges they walk along aren't given
/// away.
///
/// Its sender gets one update at a time, in order. The share keeps following the location while an update is on its
/// way, so it ends when it should even with a slow sender; a location that comes meanwhile waits, and only the latest
/// goes. An update that's waiting when the share ends is dropped, and one on its way is cancelled, so the end goes
/// next.
///
/// It ends when its time runs out, when the app calls ``stop()``, when the person stops letting the app have their
/// location, or when the system stops giving locations; every end sends an update that says so. A share runs until it
/// ends, even when the app lets go of it, so stop one the app no longer wants. To carry a share on after the app
/// relaunches, keep the end date and the next sequence number from its last update, and make a new share with
/// ``init(until:startingAt:precision:policy:source:sender:clock:now:log:)``.
public actor LocationShare {
    /// How precise the shared locations are.
    public nonisolated let precision: LocationPrecision
    /// When updates go.
    public nonisolated let policy: Policy

    /// Where the share is in its life, now.
    public nonisolated var state: State {
        broadcast.state
    }

    /// When a share ends by itself.
    enum Ending {
        /// This long after it starts.
        case after(Duration)
        /// On this date.
        case until(Date)
    }

    let ending: Ending
    let source: any LocationSource
    let sender: any LocationSender
    let stopwatch: Stopwatch
    let now: @Sendable () -> Date
    let log: Log
    nonisolated let broadcast = StateBroadcast<State>(.ready)

    /// Which start the share is in: each start counts one more, and the tasks of an earlier one find they're stale.
    var attempt = 0
    var nextSequence: Int
    var endDate: Date?
    /// The coarsened location sent last, and when, by the stopwatch.
    var lastSent: Location?
    var lastSentAt = Duration.zero
    /// The latest recent location, as measured.
    var latest: Location?
    /// The latest location that moved far enough but came too soon after the last update, or while the first was on
    /// its way.
    var pending: Location?
    var isSendingFirst = false
    var startResult: Result<Void, PlacesError>?
    var startWaiter: CheckedContinuation<Result<Void, PlacesError>, Never>?
    var watching: Task<Void, Never>?
    var firstLocationTimer: Task<Void, Never>?
    var expiry: Task<Void, Never>?
    var updateTimer: Task<Void, Never>?

    /// The updates waiting for the one on its way, in order.
    var waiting: [Outgoing] = []
    /// The update with the sender now.
    var inFlight: InFlight?
    /// Whether an end is waiting to go or with the sender: from when it's queued until the sender returns from it.
    var isEndPending = false
    var endWaiters: [CheckedContinuation<Void, Never>] = []

    /// Creates a share that runs for `duration` from when it starts.
    ///
    /// - Parameters:
    ///   - duration: How long the share runs once started.
    ///   - precision: How precise the shared locations are; a district's by default, the coarsest.
    ///   - policy: When updates go; ``Policy/standard`` by default.
    ///   - source: Where locations come from: ``SystemLocationSource`` in the app.
    ///   - sender: The app's way of sending each update.
    ///   - clock: The clock the share's timers run on.
    ///   - now: The date, for the end date, the updates' dates and how old a location is.
    ///   - log: Where the share notes what it does, under the "places.sharing" category: starts, ends and why, updates
    ///     sent, held back, replaced and cancelled, and failures to send. Never where anyone is.
    /// - Precondition: `duration` is longer than zero.
    public init(
        duration: Duration,
        precision: LocationPrecision = .district,
        policy: Policy = .standard,
        source: any LocationSource,
        sender: any LocationSender,
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        precondition(duration > .zero, "A share runs for longer than zero.")
        self.init(
            ending: .after(duration),
            firstSequence: 0,
            precision: precision,
            policy: policy,
            source: source,
            sender: sender,
            clock: clock,
            now: now,
            log: log
        )
    }

    /// Creates a share that runs until `endDate`, numbering its updates from `sequence`: to carry a share on after
    /// the app relaunches. A share whose end date has passed sends only its end when it starts.
    ///
    /// - Parameters:
    ///   - endDate: When the share ends by itself.
    ///   - sequence: The sequence number of its first update: one more than the last one sent before.
    ///   - precision: How precise the shared locations are; a district's by default, the coarsest.
    ///   - policy: When updates go; ``Policy/standard`` by default.
    ///   - source: Where locations come from.
    ///   - sender: The app's way of sending each update.
    ///   - clock: The clock the share's timers run on.
    ///   - now: The date, for the updates' dates and how old a location is.
    ///   - log: Where the share notes what it does, under the "places.sharing" category.
    public init(
        until endDate: Date,
        startingAt sequence: Int = 0,
        precision: LocationPrecision = .district,
        policy: Policy = .standard,
        source: any LocationSource,
        sender: any LocationSender,
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        self.init(
            ending: .until(endDate),
            firstSequence: sequence,
            precision: precision,
            policy: policy,
            source: source,
            sender: sender,
            clock: clock,
            now: now,
            log: log
        )
    }

    init(
        ending: Ending,
        firstSequence: Int,
        precision: LocationPrecision,
        policy: Policy,
        source: any LocationSource,
        sender: any LocationSender,
        clock: some Clock<Duration>,
        now: @escaping @Sendable () -> Date,
        log: Log
    ) {
        var log = log
        log.category = "places.sharing"
        self.ending = ending
        nextSequence = firstSequence
        self.precision = precision
        self.policy = policy
        self.source = source
        self.sender = sender
        stopwatch = Stopwatch(clock)
        self.now = now
        self.log = log
    }

    // MARK: Starting and stopping

    /// Starts the share, and returns once its first update has gone.
    ///
    /// When the app hasn't asked yet, it asks the person for while-in-use access first. Then it waits, up to the
    /// policy's ``Policy/firstLocationTimeout``, for a recent location, and hands it to the sender. A start that throws
    /// before handing over its first update leaves the share ``State/ready``, to start again; one stopped meanwhile
    /// leaves it ended. Once the first update is with the sender, the other side has the share: stopping it then, the
    /// person taking permission away, or the system stopping its locations ends it with an end update after the
    /// first, and cancelling the task lets the first update finish. When the end date comes first, as for a share
    /// carried on after a relaunch, the share sends only its end, and this returns once it has gone.
    ///
    /// - Throws: ``PlacesError/alreadyStarted`` when the share is starting or sharing already;
    ///   ``PlacesError/ended(_:)`` when it has ended; ``PlacesError/notAuthorized(_:)`` when the person doesn't let the
    ///   app have their location; ``PlacesError/locationUnavailable`` when no recent location came in time;
    ///   ``PlacesError/sendFailed`` when the sender threw for the first update; and ``PlacesError/cancelled`` when the
    ///   share was stopped or the task cancelled first.
    public func start() async throws(PlacesError) {
        switch state {
        case .ready:
            break
        case .starting, .sharing:
            log.warning("Didn't start the share: it's \(public: state.logName)")
            throw .alreadyStarted
        case .ended(let reason):
            log.warning("Didn't start the share: it's \(public: state.logName)")
            throw .ended(reason)
        }
        attempt += 1
        let attempt = self.attempt
        setState(.starting)
        let endDate = switch ending {
        case .after(let duration): now().addingTimeInterval(duration.timeInterval)
        case .until(let date): date
        }
        self.endDate = endDate
        guard endDate > now() else {
            log.notice("The share's end date has passed: sending only its end")
            await finish(.expired)
            return
        }
        let authorization = await authorizationToStart()
        guard state == .starting else { throw .cancelled }
        guard authorization.allowsUpdates else {
            log.warning("Couldn't start the share: permission is \(public: authorization.logName)")
            setState(.ready)
            throw .notAuthorized(authorization.access)
        }
        log.info("Starting a share for \(remaining(until: endDate)) at \(public: precision.rawValue) precision")
        startFollowing(attempt: attempt)
        let result = await withTaskCancellationHandler {
            await waitForStart()
        } onCancel: {
            Task { await self.cancelStart(attempt: attempt) }
        }
        try result.get()
    }

    /// Ends the share, and returns once its end has been handed to the sender. A share that's starting ends without
    /// sending anything, and one made but not started ends at once; stopping one that has ended does nothing more,
    /// but returns once its end, if it's still on its way, has been handed over too.
    ///
    /// An update still on its way to the sender is cancelled, and the end goes once the sender has returned from it.
    public func stop() async {
        switch state {
        case .ready:
            log.info("Stopped a share that hadn't started")
            setState(.ended(.stopped))
        case .starting where isSendingFirst:
            log.info("Stopped the share while its first update was on its way")
            close(.stopped)
            finishStart(.failure(.cancelled))
            await waitForEnd()
        case .starting:
            log.info("Stopped the share while it was starting")
            tearDown()
            setState(.ended(.stopped))
            finishStart(.failure(.cancelled))
        case .sharing:
            await finish(.stopped)
        case .ended where isEndOnItsWay:
            log.debug("The share has ended: waiting for its end to go")
            await waitForEnd()
        case .ended:
            log.debug("Didn't stop the share: it has ended")
            await waitForEnd()
        }
    }

    /// The share's present state, and then each change, until it ends.
    ///
    /// Each call makes a new stream, so several readers can follow the share at once.
    public nonisolated func stateUpdates() -> AsyncStream<State> {
        broadcast.makeStream()
    }
}
