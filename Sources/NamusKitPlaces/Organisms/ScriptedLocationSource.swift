import Foundation
import Synchronization

/// A stand-in for the device's location in tests and previews: the test says what the person allows, where the device
/// is and which side of each watched region it's on, and the source reports it.
///
/// ```swift
/// let source = ScriptedLocationSource(authorization: LocationAuthorization(access: .granted(.whileInUse)))
/// let locator = Locator(source: source, clock: clock, now: { clock.date })
/// source.report(Location(coordinate: station, accuracy: .meters(10), date: clock.date))
/// let here = try await locator.currentLocation(precision: .exact)
/// ```
///
/// It behaves as the system does where the kit's services depend on it: the prompt is shown only while the system
/// could still show it, and asking for always access while the app has while-in-use access returns the permission
/// as it was, with the answer arriving through the streams. A new location stream starts with the location reported
/// last, as the system's first location is the one it kept. No location goes out while the person doesn't allow
/// updates, and only regions being watched report. Each watched region keeps the side reported last, as the system
/// does, and watching a region again starts it over. Reports held for a launch (`reportsAtLaunch`) go out at the first
/// use of the source's regions, as the system's do, to the region streams open then. What it reports goes to the
/// streams one change at a time, in the order the changes are made, and outside the lock that holds its state, so a
/// reader can stop while a report is on its way to it.
public final class ScriptedLocationSource: LocationSource {
    private struct State {
        var authorization: LocationAuthorization
        var answer: LocationAuthorization
        var hasAskedForAlways = false
        var authorizationRequests: [LocationAuthorization.Scope] = []
        var location: Location?
        var monitored: [String: MonitoredRegion]
        /// The reports held for the first use of the regions; nil once they've gone.
        var reportsAtLaunch: [RegionUpdate]?
        var authorizationWatchers: [UInt64: AsyncStream<LocationAuthorization>.Continuation] = [:]
        var locationWatchers: [UInt64: Feed<LocationUpdate>] = [:]
        var regionWatchers: [UInt64: Feed<RegionUpdate>] = [:]
        var countWaiters: [UInt64: CountWaiter] = [:]
        /// What the change being made hands the streams, in order: `change(_:)` hands it over after the lock.
        var handOuts: [@Sendable () -> Void] = []
        var lastID: UInt64 = 0

        mutating func makeID() -> UInt64 {
            lastID += 1
            return lastID
        }

        /// Queues `authorization` for every permission stream open now, and the change for every location stream.
        mutating func handOut(_ authorization: LocationAuthorization) {
            let watchers = Array(authorizationWatchers.values)
            handOuts.append { watchers.forEach { $0.yield(authorization) } }
            handOut(.authorizationChanged(authorization))
        }

        /// Queues `update` for every location stream open now.
        mutating func handOut(_ update: LocationUpdate) {
            handOut(update, to: Array(locationWatchers.values))
        }

        /// Queues `element` for `feeds`.
        mutating func handOut<Element>(_ element: Element, to feeds: [Feed<Element>]) {
            handOuts.append { feeds.forEach { $0.push(element) } }
        }

        /// Takes the waiters whose stream now has the number of watchers they wait for.
        mutating func takeReadyWaiters() -> [CheckedContinuation<Void, Never>] {
            let ready = countWaiters.filter { _, waiter in
                switch waiter.stream {
                case .locations: waiter.count == locationWatchers.count
                case .regions: waiter.count == regionWatchers.count
                }
            }
            for id in ready.keys {
                countWaiters[id] = nil
            }
            return ready.values.map(\.continuation)
        }
    }

    /// The streams whose watchers a test can wait for.
    private enum WatchedStream {
        case locations
        case regions
    }

    /// A task waiting for the number of watchers of a stream to reach a count.
    private struct CountWaiter {
        let stream: WatchedStream
        let count: Int
        let continuation: CheckedContinuation<Void, Never>
    }

    private let state: Mutex<State>
    /// Held while a change's values are handed to the streams, so they go one change at a time, in the order the
    /// changes are made. It's never taken under `state`, nor when a stream ends, so a stream can end while a value is
    /// handed to it.
    private let handOut = Mutex(())

    /// Creates a source.
    ///
    /// - Parameters:
    ///   - authorization: What the person allows at the start; not asked yet by default.
    ///   - answer: What the person answers when asked; while in use, with full accuracy, by default.
    ///   - location: Where the device was last, given first to each new location stream; none by default.
    ///   - monitored: Regions already watched, as the system keeps them from an earlier launch, by identifier, each
    ///     with the side it last reported.
    ///   - reportsAtLaunch: Reports the system holds for the app, as it does for the crossing that woke it. They go
    ///     out at the first use of the source's regions: reading ``monitoredRegions``, starting or stopping one, or
    ///     opening ``regionUpdates()``; to the region streams open then, the one being opened included, and to no one
    ///     if none is. A report for a region not watched is left out.
    public init(
        authorization: LocationAuthorization = .notDetermined,
        answer: LocationAuthorization = LocationAuthorization(access: .granted(.whileInUse)),
        location: Location? = nil,
        monitored: [String: MonitoredRegion] = [:],
        reportsAtLaunch: [RegionUpdate] = []
    ) {
        state = Mutex(State(
            authorization: authorization,
            answer: answer,
            location: location,
            monitored: monitored,
            reportsAtLaunch: reportsAtLaunch
        ))
    }

    // MARK: Setting it up

    /// What the person answers when the app asks for permission.
    public var answer: LocationAuthorization {
        get { state.withLock { $0.answer } }
        set { state.withLock { $0.answer = newValue } }
    }

    /// Changes the permission, as the person does in Settings, and reports the change to every permission and location
    /// stream. Setting the permission it already has reports nothing.
    public func setAuthorization(_ authorization: LocationAuthorization) {
        change { state in
            Self.apply(authorization, to: &state)
        }
    }

    /// Reports that the device is at `location` to every location stream, and keeps it as the location a new stream
    /// starts with. Nothing goes out while the permission doesn't allow updates.
    public func report(_ location: Location) {
        change { state in
            state.location = location
            guard state.authorization.allowsUpdates else { return }
            state.handOut(.location(location))
        }
    }

    /// Reports to every location stream that the device can't tell where it is for now.
    public func reportUnavailable() {
        change { state in
            state.handOut(.unavailable)
        }
    }

    /// Ends every location stream open now, as the system does when it stops giving locations for good.
    public func finishLocationUpdates() {
        let watchers = state.withLock { Array($0.locationWatchers.values) }
        for watcher in watchers {
            watcher.finish()
        }
    }

    /// Reports to every region stream that the device is on the `state` side of the region watched under
    /// `identifier`, first seen at `date`, and keeps it as the region's side.
    ///
    /// - Returns: Whether it was reported: false when no region is watched under `identifier`.
    @discardableResult
    public func report(_ state: RegionState, for identifier: String, at date: Date) -> Bool {
        change { current in
            Self.deliver(RegionUpdate(identifier: identifier, state: state, date: date), in: &current)
        }
    }

    // MARK: What the app did

    /// The scope of every permission request, in order.
    public var authorizationRequests: [LocationAuthorization.Scope] {
        state.withLock { $0.authorizationRequests }
    }

    /// How many location streams are open: while any is, the device would be following its location.
    public var locationWatcherCount: Int {
        state.withLock { $0.locationWatchers.count }
    }

    /// How many region streams are open.
    public var regionWatcherCount: Int {
        state.withLock { $0.regionWatchers.count }
    }

    /// Returns once exactly `count` location streams are open, such as once the code under test has started
    /// following the location, or once it has stopped. It returns early if the waiting task is cancelled.
    public func waitForLocationWatchers(count: Int) async {
        await waitForWatchers(of: .locations, count: count)
    }

    /// Returns once exactly `count` region streams are open. It returns early if the waiting task is cancelled.
    public func waitForRegionWatchers(count: Int) async {
        await waitForWatchers(of: .regions, count: count)
    }

    /// Returns once the code under test has handled everything reported so far: once every location and region
    /// stream has taken each update and asked for the next, as a loop over a stream does when it has finished with
    /// the last one.
    ///
    /// ```swift
    /// source.report(nearby)
    /// await source.waitUntilHandled()
    /// #expect(sender.updates.count == 1) // the share has decided about `nearby`
    /// ```
    public func waitUntilHandled() async {
        let feeds = state.withLock { state in
            (Array(state.locationWatchers.values), Array(state.regionWatchers.values))
        }
        for feed in feeds.0 {
            await feed.waitUntilHandled()
        }
        for feed in feeds.1 {
            await feed.waitUntilHandled()
        }
    }

    // MARK: LocationSource

    /// What the person allows now.
    public var authorization: LocationAuthorization {
        get async {
            state.withLock { $0.authorization }
        }
    }

    /// Records the request and, if the system could show its prompt now, takes ``answer`` as the person's answer.
    public func requestAuthorization(_ scope: LocationAuthorization.Scope) async -> LocationAuthorization {
        change { state in
            state.authorizationRequests.append(scope)
            let before = state.authorization
            guard before.canAsk(for: scope, hasAskedForAlways: state.hasAskedForAlways) else { return before }
            if scope == .always {
                state.hasAskedForAlways = true
            }
            Self.apply(state.answer, to: &state)
            // Going from while in use to always, the system reports the answer only through the streams.
            return before.access == .granted(.whileInUse) ? before : state.authorization
        }
    }

    /// The present permission, and then each one ``setAuthorization(_:)`` or an answer sets.
    public func authorizationUpdates() -> AsyncStream<LocationAuthorization> {
        let (stream, continuation) = AsyncStream.makeStream(of: LocationAuthorization.self)
        let id = state.withLock { $0.makeID() }
        continuation.onTermination = { [weak self] _ in
            self?.state.withLock { _ = $0.authorizationWatchers.removeValue(forKey: id) }
        }
        change { state in
            state.authorizationWatchers[id] = continuation
            state.handOuts.append { [present = state.authorization] in continuation.yield(present) }
        }
        return stream
    }

    /// The location reported last, if the permission allows it, and then what the test reports.
    public func locationUpdates() -> AsyncStream<LocationUpdate> {
        let id = state.withLock { $0.makeID() }
        let feed = Feed<LocationUpdate> { [weak self] in
            self?.removeWatcher(id, of: .locations)
        }
        let ready = change { state in
            state.locationWatchers[id] = feed
            if let location = state.location, state.authorization.allowsUpdates {
                state.handOut(.location(location), to: [feed])
            }
            return state.takeReadyWaiters()
        }
        ready.forEach { $0.resume() }
        return feed.makeStream()
    }

    /// Starts watching `region` under `identifier`, its side unknown, as the system starts a region over.
    public func startMonitoring(_ region: Region, identifier: String) async {
        change { state in
            Self.releaseReportsAtLaunch(in: &state)
            state.monitored[identifier] = MonitoredRegion(region: region)
        }
    }

    /// Stops watching the region under `identifier`.
    public func stopMonitoring(_ identifier: String) async {
        change { state in
            Self.releaseReportsAtLaunch(in: &state)
            state.monitored[identifier] = nil
        }
    }

    /// The regions being watched, each with the side reported last. At the first use of the regions, they're the
    /// regions as they were before the reports held for the launch go out.
    public var monitoredRegions: [String: MonitoredRegion] {
        get async {
            change { state in
                let regions = state.monitored
                Self.releaseReportsAtLaunch(in: &state)
                return regions
            }
        }
    }

    /// What the test reports about the regions being watched.
    public func regionUpdates() -> AsyncStream<RegionUpdate> {
        let id = state.withLock { $0.makeID() }
        let feed = Feed<RegionUpdate> { [weak self] in
            self?.removeWatcher(id, of: .regions)
        }
        let ready = change { state in
            state.regionWatchers[id] = feed
            Self.releaseReportsAtLaunch(in: &state)
            return state.takeReadyWaiters()
        }
        ready.forEach { $0.resume() }
        return feed.makeStream()
    }

    // MARK: Inside

    private func removeWatcher(_ id: UInt64, of stream: WatchedStream) {
        let ready = state.withLock { state in
            switch stream {
            case .locations: state.locationWatchers[id] = nil
            case .regions: state.regionWatchers[id] = nil
            }
            return state.takeReadyWaiters()
        }
        ready.forEach { $0.resume() }
    }

    private func waitForWatchers(of stream: WatchedStream, count: Int) async {
        let id = state.withLock { $0.makeID() }
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                let isWaiting = state.withLock { state in
                    let current = switch stream {
                    case .locations: state.locationWatchers.count
                    case .regions: state.regionWatchers.count
                    }
                    guard !Task.isCancelled, current != count else { return false }
                    state.countWaiters[id] = CountWaiter(stream: stream, count: count, continuation: continuation)
                    return true
                }
                if !isWaiting {
                    continuation.resume()
                }
            }
        } onCancel: {
            state.withLock { $0.countWaiters.removeValue(forKey: id) }?.continuation.resume()
        }
    }
}

// Inside: each change made under the state's lock, with what it hands the streams handed over after it; regions too.
extension ScriptedLocationSource {
    /// Makes `body`'s change to the state under its lock, then hands the streams what the change queued, after the
    /// lock: one change at a time, in the order they're made.
    private func change<Result: Sendable>(_ body: (inout State) -> Result) -> Result {
        handOut.withLock { _ in
            let (result, handOuts) = state.withLock { state in
                let result = body(&state)
                defer { state.handOuts = [] }
                return (result, state.handOuts)
            }
            handOuts.forEach { $0() }
            return result
        }
    }

    /// Sets the authorization to `authorization`, and reports it if it changed.
    private static func apply(_ authorization: LocationAuthorization, to state: inout State) {
        guard authorization != state.authorization else { return }
        state.authorization = authorization
        state.handOut(authorization)
    }

    /// Queues `update` for every region stream and keeps its side, if its region is watched. Says whether it is.
    private static func deliver(_ update: RegionUpdate, in state: inout State) -> Bool {
        guard state.monitored[update.identifier] != nil else { return false }
        state.monitored[update.identifier]?.state = update.state
        state.monitored[update.identifier]?.date = update.state == .unknown ? nil : update.date
        state.handOut(update, to: Array(state.regionWatchers.values))
        return true
    }

    /// Queues the reports held for the launch, the first time the regions are used.
    private static func releaseReportsAtLaunch(in state: inout State) {
        guard let reports = state.reportsAtLaunch else { return }
        state.reportsAtLaunch = nil
        for update in reports {
            _ = deliver(update, in: &state)
        }
    }
}
