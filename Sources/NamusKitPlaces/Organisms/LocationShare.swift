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
/// network itself. Every location is coarsened to the share's ``precision`` first, a city's by default, and a
/// coarse share stays in its cell while the person is near its edge, so the cell edges they walk along aren't given
/// away.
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
    /// Where the share is in its life.
    public private(set) var state: State = .ready

    private enum Ending {
        case after(Duration)
        case at(Date)
    }

    private let ending: Ending
    private let source: any LocationSource
    private let sender: any LocationSender
    private let stopwatch: Stopwatch
    private let now: @Sendable () -> Date
    private let log: Log

    private var nextSequence: Int
    private var endDate: Date?
    /// The coarsened location sent last, and when, by the stopwatch.
    private var lastSent: Location?
    private var lastSentAt = Duration.zero
    /// The latest recent location, as measured.
    private var latest: Location?
    /// The latest location that moved far enough but came too soon after the last update.
    private var pending: Location?
    private var isSendingFirst = false
    private var startResult: Result<Void, PlacesError>?
    private var startWaiter: CheckedContinuation<Result<Void, PlacesError>, Never>?
    private var watching: Task<Void, Never>?
    private var firstLocationTimer: Task<Void, Never>?
    private var expiry: Task<Void, Never>?
    private var updateTimer: Task<Void, Never>?
    /// The last update handed to the sender: each waits for the one before it.
    private var lastSend: Task<Bool, Never>?
    private var stateWatchers: [UInt64: AsyncStream<State>.Continuation] = [:]
    private var lastWatcherID: UInt64 = 0

    /// Creates a share that runs for `duration` from when it starts.
    ///
    /// - Parameters:
    ///   - duration: How long the share runs once started.
    ///   - precision: How precise the shared locations are; a city's by default, the coarsest.
    ///   - policy: When updates go; ``Policy/standard`` by default.
    ///   - source: Where locations come from: ``SystemLocationSource`` in the app.
    ///   - sender: The app's way of sending each update.
    ///   - clock: The clock the share's timers run on.
    ///   - now: The date, for the end date, the updates' dates and how old a location is.
    ///   - log: Where the share notes what it does, under the "places.sharing" category: starts, ends and why, updates
    ///     sent and held back, and failures to send. Never where anyone is.
    /// - Precondition: `duration` is longer than zero.
    public init(
        duration: Duration,
        precision: LocationPrecision = .city,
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
    ///   - precision: How precise the shared locations are; a city's by default, the coarsest.
    ///   - policy: When updates go; ``Policy/standard`` by default.
    ///   - source: Where locations come from.
    ///   - sender: The app's way of sending each update.
    ///   - clock: The clock the share's timers run on.
    ///   - now: The date, for the updates' dates and how old a location is.
    ///   - log: Where the share notes what it does, under the "places.sharing" category.
    public init(
        until endDate: Date,
        startingAt sequence: Int = 0,
        precision: LocationPrecision = .city,
        policy: Policy = .standard,
        source: any LocationSource,
        sender: any LocationSender,
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        self.init(
            ending: .at(endDate),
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

    private init(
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
    /// sends nothing and leaves the share ``State/ready``, to start again; one stopped meanwhile leaves it ended.
    ///
    /// - Throws: ``PlacesError/alreadyStarted`` when the share has started before; ``PlacesError/notPermitted(_:)``
    ///   when the person doesn't let the app have their location; ``PlacesError/locationUnavailable`` when no recent
    ///   location came in time; ``PlacesError/sendFailed`` when the sender threw for the first update; and
    ///   ``PlacesError/cancelled`` when the share was stopped or the task cancelled first.
    public func start() async throws(PlacesError) {
        guard state == .ready else {
            log.warning("Didn't start the share: it's \(public: state.logName)")
            throw .alreadyStarted
        }
        setState(.starting)
        let endDate = switch ending {
        case .after(let duration): now().addingTimeInterval(duration.timeInterval)
        case .at(let date): date
        }
        self.endDate = endDate
        guard endDate > now() else {
            log.notice("The share's end date has passed: sending only its end")
            await finish(.expired)
            return
        }
        var permission = await source.permission
        if permission.access == .notDetermined {
            log.info("Asking for location permission whileInUse")
            permission = await source.requestPermission(.whileInUse)
            log.notice("Location permission after asking: \(public: permission.logName)")
        }
        guard state == .starting else { throw .cancelled }
        guard permission.allowsUpdates else {
            log.warning("Couldn't start the share: permission is \(public: permission.logName)")
            setState(.ready)
            throw .notPermitted(permission.access)
        }
        log.info("Starting a share for \(remaining(until: endDate)) at \(public: precision.rawValue) precision")
        startResult = nil
        let updates = source.locationUpdates()
        watching = Task {
            for await update in updates {
                await self.receive(update)
            }
            await self.sourceEnded()
        }
        let deadline = stopwatch.elapsed + policy.firstLocationTimeout
        firstLocationTimer = Task { [stopwatch] in
            do {
                try await stopwatch.sleep(until: deadline)
            } catch {
                return
            }
            self.firstLocationTimedOut()
        }
        let result = await withTaskCancellationHandler {
            await waitForStart()
        } onCancel: {
            Task { await self.cancelStart() }
        }
        try result.get()
    }

    /// Ends the share, and returns once its end has been handed to the sender. A share that's starting ends without
    /// sending anything, and one made but not started ends at once; stopping one that has ended does nothing.
    public func stop() async {
        switch state {
        case .ready:
            log.info("Stopped a share that hadn't started")
            setState(.ended(.stopped))
        case .starting:
            log.info("Stopped the share while it was starting")
            tearDown()
            setState(.ended(.stopped))
            finishStart(.failure(.cancelled))
        case .sharing:
            await end(.stopped)
        case .ended:
            log.debug("Didn't stop the share: it has ended")
        }
    }

    /// The share's present state, and then each change, until it ends.
    public func stateUpdates() -> AsyncStream<State> {
        let (stream, continuation) = AsyncStream.makeStream(of: State.self)
        continuation.yield(state)
        if case .ended = state {
            continuation.finish()
            return stream
        }
        lastWatcherID += 1
        let id = lastWatcherID
        stateWatchers[id] = continuation
        continuation.onTermination = { _ in
            Task { await self.removeStateWatcher(id) }
        }
        return stream
    }

    // MARK: Following the location

    private func receive(_ update: LocationUpdate) async {
        switch update {
        case .permissionChanged(let permission) where !permission.allowsUpdates:
            log.notice("Location permission changed to \(public: permission.logName)")
            switch state {
            case .starting: failStart(.notPermitted(permission.access))
            case .sharing: await end(.permissionRevoked)
            case .ready, .ended: break
            }
        case .permissionChanged(let permission):
            log.notice("Location permission changed to \(public: permission.logName)")
        case .unavailable:
            log.debug("The location is unavailable for now")
        case .location(let location):
            guard policy.isFresh(location, now: now()) else {
                log.debug("Left out a location older than the maximum age")
                return
            }
            switch state {
            case .starting: await sendFirst(location)
            case .sharing: await consider(location)
            case .ready, .ended: break
            }
        }
    }

    private func sendFirst(_ location: Location) async {
        guard !isSendingFirst else {
            // The first update is on its way: this one waits for it.
            pending = location
            return
        }
        isSendingFirst = true
        let shared = precision.coarsen(location, after: nil)
        let sent = await send(.location(shared), kind: "first").value
        isSendingFirst = false
        guard state == .starting else { return }
        guard sent else {
            failStart(.sendFailed)
            return
        }
        firstLocationTimer?.cancel()
        firstLocationTimer = nil
        latest = location
        lastSent = shared
        lastSentAt = stopwatch.elapsed
        setState(.sharing)
        startExpiry()
        scheduleUpdateTimer()
        finishStart(.success(()))
        if let next = pending {
            pending = nil
            await consider(next)
        }
    }

    /// Sends `location` if it moved far enough and the minimum interval has passed, holds it if it came too soon, and
    /// leaves it out if it didn't move.
    private func consider(_ location: Location) async {
        guard state == .sharing, let lastSent else { return }
        latest = location
        let candidate = precision.coarsen(location, after: lastSent)
        switch policy.step(for: candidate, lastSent: lastSent, lastSentAt: lastSentAt, now: stopwatch.elapsed) {
        case .skip:
            if pending != nil {
                log.debug("Dropped a held move: the location came back")
            }
            pending = nil
            log.debug("Left out a location that hadn't moved far enough")
        case .wait:
            let wasWaiting = pending != nil
            pending = location
            log.debug("Holding a move until the minimum interval has passed")
            if !wasWaiting {
                scheduleUpdateTimer()
            }
        case .send:
            pending = nil
            await sendLocation(candidate, kind: "move")
        }
    }

    /// When the minimum interval after a held move, or the heartbeat, is due.
    private func updateTimerFired() async {
        guard state == .sharing, let lastSent else { return }
        let elapsed = stopwatch.elapsed
        if let held = pending, elapsed >= lastSentAt + policy.minimumInterval {
            pending = nil
            let candidate = precision.coarsen(held, after: lastSent)
            if policy.step(for: candidate, lastSent: lastSent, lastSentAt: lastSentAt, now: elapsed) == .send {
                await sendLocation(candidate, kind: "held move")
                return
            }
        }
        if elapsed >= lastSentAt + policy.heartbeatInterval {
            let shared = latest.map { precision.coarsen($0, after: lastSent) } ?? lastSent
            await sendLocation(shared, kind: "heartbeat")
            return
        }
        scheduleUpdateTimer()
    }

    private func sendLocation(_ shared: Location, kind: StaticString) async {
        lastSent = shared
        lastSentAt = stopwatch.elapsed
        scheduleUpdateTimer()
        _ = await send(.location(shared), kind: kind).value
    }

    /// Wakes the share when the next held move or heartbeat is due.
    private func scheduleUpdateTimer() {
        updateTimer?.cancel()
        let heartbeat = lastSentAt + policy.heartbeatInterval
        let wake = pending == nil ? heartbeat : min(heartbeat, lastSentAt + policy.minimumInterval)
        updateTimer = Task { [stopwatch] in
            do {
                try await stopwatch.sleep(until: wake)
            } catch {
                return
            }
            await self.updateTimerFired()
        }
    }

    private func startExpiry() {
        guard let endDate else { return }
        let deadline = stopwatch.elapsed + remaining(until: endDate)
        expiry = Task { [stopwatch] in
            do {
                try await stopwatch.sleep(until: deadline)
            } catch {
                return
            }
            await self.end(.expired)
        }
    }

    // MARK: Ending

    /// Ends a share that's sharing.
    private func end(_ reason: EndReason) async {
        guard state == .sharing else { return }
        await finish(reason)
    }

    /// Stops everything, and sends the end.
    private func finish(_ reason: EndReason) async {
        tearDown()
        setState(.ended(reason))
        log.info("Ended the share: \(public: reason.rawValue); the end is update \(nextSequence)")
        _ = await send(.ended(reason), kind: "end", failureLevel: .error).value
    }

    private func sourceEnded() async {
        switch state {
        case .starting:
            log.warning("The system stopped giving locations before the share started")
            failStart(.locationUnavailable)
        case .sharing:
            log.warning("The system stopped giving locations")
            await end(.locationUnavailable)
        case .ready, .ended:
            break
        }
    }

    private func firstLocationTimedOut() {
        guard state == .starting, !isSendingFirst else { return }
        log.error("Couldn't start the share: no recent location within \(policy.firstLocationTimeout)")
        failStart(.locationUnavailable)
    }

    private func cancelStart() {
        guard state == .starting else { return }
        log.info("The start was cancelled")
        failStart(.cancelled)
    }

    /// Puts a share that's starting back to ready, and tells its start why.
    private func failStart(_ error: PlacesError) {
        guard state == .starting else { return }
        tearDown()
        setState(.ready)
        finishStart(.failure(error))
    }

    private func tearDown() {
        for task in [watching, firstLocationTimer, expiry, updateTimer] {
            task?.cancel()
        }
        watching = nil
        firstLocationTimer = nil
        expiry = nil
        updateTimer = nil
        pending = nil
    }

    // MARK: Inside

    private func waitForStart() async -> Result<Void, PlacesError> {
        if let startResult {
            return startResult
        }
        return await withCheckedContinuation { continuation in
            startWaiter = continuation
        }
    }

    private func finishStart(_ result: Result<Void, PlacesError>) {
        if let startWaiter {
            self.startWaiter = nil
            startResult = nil
            startWaiter.resume(returning: result)
        } else {
            startResult = result
        }
    }

    /// Hands an update to the sender once the one before it has gone, and says whether it went.
    private func send(
        _ content: Update.Content,
        kind: StaticString,
        failureLevel: LogLevel = .warning
    ) -> Task<Bool, Never> {
        guard let endDate else { return Task { false } }
        let update = Update(sequence: nextSequence, content: content, endDate: endDate, date: now())
        nextSequence += 1
        let previous = lastSend
        let task = Task { [sender, log] in
            _ = await previous?.value
            do {
                try await sender.send(update)
                log.debug("Sent update \(update.sequence): \(public: kind)")
                return true
            } catch {
                log.write("Couldn't send update \(update.sequence), the \(public: kind): \(error)", at: failureLevel)
                return false
            }
        }
        lastSend = task
        return task
    }

    private func setState(_ newState: State) {
        guard newState != state else { return }
        state = newState
        log.debug("The share is \(public: newState.logName)")
        for watcher in stateWatchers.values {
            watcher.yield(newState)
        }
        if case .ended = newState {
            let watchers = stateWatchers.values
            stateWatchers = [:]
            for watcher in watchers {
                watcher.finish()
            }
        }
    }

    private func removeStateWatcher(_ id: UInt64) {
        stateWatchers[id] = nil
    }

    private func remaining(until endDate: Date) -> Duration {
        .seconds(max(0, endDate.timeIntervalSince(now())))
    }
}

extension LocationShare.State {
    /// The state's name for logs: "ready", "starting", "sharing" or "ended".
    var logName: String {
        switch self {
        case .ready: "ready"
        case .starting: "starting"
        case .sharing: "sharing"
        case .ended(let reason): "ended (\(reason.rawValue))"
        }
    }
}
