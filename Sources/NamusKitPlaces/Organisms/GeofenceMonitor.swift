import Foundation
import NamusKitCore

/// Tells the app when the device enters or leaves its geofences, once each crossing has lasted.
///
/// ```swift
/// let monitor = GeofenceMonitor(source: SystemLocationSource(log: log), log: log)
/// try await monitor.add(Geofence(id: "home", region: Region(center: doorstep, radius: .meters(150))))
/// for await event in monitor.events {
///     notify(event.crossing == .entered ? "Arrived home" : "Left home")
/// }
/// ```
///
/// The monitor has the system watch each geofence through its ``LocationSource``, and debounces what the system
/// reports: a new side counts once the device has stayed on it for the ``debounce``, so a location that wanders over
/// the edge and back isn't a crossing, and the same side reported twice is one. The first side the system reports for
/// a geofence is learned quietly, since the device didn't cross anything to get there, unless the app said which side
/// to assume when it added the geofence.
///
/// The system keeps watching while the app isn't running, and, with always access, wakes it when the device crosses
/// an edge: make the monitor and add the geofences again early at launch, to hear about it. ``replaceAll(with:)`` does
/// that in one call, and stops any region left from an earlier launch.
public actor GeofenceMonitor {
    /// How long the device must stay on a new side of a geofence for it to count as a crossing.
    public nonisolated let debounce: Duration
    /// The most geofences the monitor watches at once: the system watches about 20 regions for each app, for all its
    /// parts together.
    public nonisolated let limit: Int
    /// Each crossing, in order: one stream, for one loop in the app, for the monitor's life.
    public nonisolated let events: AsyncStream<Event>

    private let eventsContinuation: AsyncStream<Event>.Continuation
    private let source: any LocationSource
    private let stopwatch: Stopwatch
    private let log: Log
    private var watched: [String: Geofence] = [:]
    private var trackers: [String: RegionTracker] = [:]
    private var debounceTimers: [String: Task<Void, Never>] = [:]
    private var listening: Task<Void, Never>?

    /// The smallest radius the system watches as given; it watches a smaller region as if it were this one.
    static let smallestReliableRadius = Distance.meters(100)

    /// Creates a monitor.
    ///
    /// - Parameters:
    ///   - source: Where the system's reports come from: ``SystemLocationSource`` in the app.
    ///   - debounce: How long the device must stay on a new side for it to count; 30 seconds by default.
    ///   - limit: The most geofences watched at once; 20 by default. Lower it when other parts of the app watch
    ///     regions too.
    ///   - clock: The clock the debounce runs on.
    ///   - log: Where the monitor notes what it does, under the "places.geofences" category: geofences watched and
    ///     no longer watched, crossings and those dropped, by redacted identifier. Never where anyone or any place is.
    public init(
        source: any LocationSource,
        debounce: Duration = .seconds(30),
        limit: Int = 20,
        clock: some Clock<Duration> = ContinuousClock(),
        log: Log = .disabled
    ) {
        var log = log
        log.category = "places.geofences"
        self.source = source
        self.debounce = max(debounce, .zero)
        self.limit = limit
        stopwatch = Stopwatch(clock)
        self.log = log
        (events, eventsContinuation) = AsyncStream.makeStream(of: Event.self)
    }

    deinit {
        listening?.cancel()
        for timer in debounceTimers.values {
            timer.cancel()
        }
        eventsContinuation.finish()
    }

    /// The geofences being watched, by identifier.
    public var geofences: [Geofence] {
        watched.values.sorted { $0.id < $1.id }
    }

    /// Which side of the geofence `id` the device is on, as last confirmed: unknown until the system has reported it,
    /// and for a geofence that isn't watched.
    public func state(of id: String) -> RegionState {
        trackers[id]?.confirmed ?? .unknown
    }

    /// Starts watching `geofence`, replacing the one with its identifier, if any.
    ///
    /// - Parameters:
    ///   - geofence: The geofence to watch.
    ///   - state: The side to take the device to be on: unknown by default, so the first side the system reports is
    ///     learned quietly. Pass ``RegionState/outside`` to hear an entry when the device turns out to be inside.
    /// - Throws: ``PlacesError/tooManyGeofences(limit:)`` when the monitor already watches ``limit`` others.
    public func add(_ geofence: Geofence, assuming state: RegionState = .unknown) async throws(PlacesError) {
        guard watched[geofence.id] != nil || watched.count < limit else {
            log.warning("Didn't watch \(redacted: geofence.id): \(limit) geofences are watched already")
            throw .tooManyGeofences(limit: limit)
        }
        watch(geofence, assuming: state)
        await source.startMonitoring(geofence.region, identifier: geofence.id)
    }

    /// Stops watching the geofence `id`, here and in the system. Does nothing more when it isn't watched.
    public func remove(_ id: String) async {
        if forget(id) {
            log.info("Stopped watching \(redacted: id); \(watched.count) left")
        } else {
            log.debug("Asked the system to stop watching \(redacted: id), which this monitor didn't watch")
        }
        await source.stopMonitoring(id)
    }

    /// Watches exactly `geofences`: adds the new ones, replaces the changed ones and stops the rest, including any
    /// region the source still watches from an earlier launch. A geofence that hasn't changed keeps its state.
    ///
    /// - Parameter geofences: The geofences to watch. Of two with one identifier, the later one counts.
    /// - Throws: ``PlacesError/tooManyGeofences(limit:)`` when there are more than ``limit``; then nothing changes.
    public func replaceAll(with geofences: [Geofence]) async throws(PlacesError) {
        let wanted = Dictionary(geofences.map { ($0.id, $0) }, uniquingKeysWith: { _, later in later })
        guard wanted.count <= limit else {
            log.warning("Didn't replace the geofences: \(wanted.count) is more than \(limit)")
            throw .tooManyGeofences(limit: limit)
        }
        let monitored = await source.monitoredIdentifiers
        let unwanted = monitored.union(watched.keys).subtracting(wanted.keys)
        for id in unwanted.sorted() {
            forget(id)
            await source.stopMonitoring(id)
        }
        var added = 0
        for geofence in wanted.values.sorted(by: { $0.id < $1.id })
        where watched[geofence.id] != geofence || !monitored.contains(geofence.id) {
            watch(geofence, assuming: .unknown)
            await source.startMonitoring(geofence.region, identifier: geofence.id)
            added += 1
        }
        log.info("Replaced the geofences: \(added) watched anew, \(unwanted.count) stopped, \(wanted.count) in all")
    }

    // MARK: The system's reports

    private func receive(_ update: RegionUpdate) {
        let id = update.identifier
        guard var tracker = trackers[id] else {
            log.debug("Dropped a report for \(redacted: id), which this monitor doesn't watch")
            return
        }
        let reception = tracker.receive(update.state, at: update.date)
        trackers[id] = tracker
        switch reception {
        case .ignored:
            log.debug("The system can't tell which side of \(redacted: id) the device is on")
        case .unchanged:
            log.debug("The device is still \(public: update.state.rawValue) \(redacted: id)")
        case .alreadyPending:
            log.debug("The device is still \(public: update.state.rawValue) \(redacted: id), waiting to confirm")
        case .droppedFlicker:
            debounceTimers.removeValue(forKey: id)?.cancel()
            log.debug("Dropped a crossing of \(redacted: id) that didn't last")
        case .pending(let generation):
            debounceTimers.removeValue(forKey: id)?.cancel()
            guard debounce > .zero else {
                confirm(id, generation: generation)
                return
            }
            log.debug("The device may be \(public: update.state.rawValue) \(redacted: id): waiting \(debounce)")
            let deadline = stopwatch.elapsed + debounce
            debounceTimers[id] = Task { [weak self, stopwatch] in
                do {
                    try await stopwatch.sleep(until: deadline)
                } catch {
                    return
                }
                await self?.confirm(id, generation: generation)
            }
        }
    }

    private func confirm(_ id: String, generation: Int) {
        guard var tracker = trackers[id] else { return }
        let confirmation = tracker.confirm(generation)
        trackers[id] = tracker
        switch confirmation {
        case .crossed(let crossing, let date):
            debounceTimers[id] = nil
            log.info("The device \(public: crossing.rawValue) \(redacted: id)")
            eventsContinuation.yield(Event(geofenceID: id, crossing: crossing, date: date))
        case .learned(let state):
            debounceTimers[id] = nil
            log.debug("Learned the device is \(public: state.rawValue) \(redacted: id)")
        case .stale:
            break
        }
    }

    // MARK: Inside

    /// Returns once every debounce running now has finished: for tests, which move the clock past the debounces
    /// first, since a debounce that lasts quietly leaves nothing else to wait for.
    func waitForDebounces() async {
        for timer in Array(debounceTimers.values) {
            await timer.value
        }
    }

    /// Keeps `geofence` with a fresh tracker, and listens to the system's reports.
    private func watch(_ geofence: Geofence, assuming state: RegionState) {
        let isReplacing = watched[geofence.id] != nil
        watched[geofence.id] = geofence
        trackers[geofence.id] = RegionTracker(assuming: state)
        debounceTimers.removeValue(forKey: geofence.id)?.cancel()
        startListening()
        let verb: StaticString = isReplacing ? "Replaced" : "Watching"
        let count = watched.count
        log.info("\(public: verb) \(redacted: geofence.id), assuming \(public: state.rawValue); \(count) of \(limit)")
        if geofence.region.radius < Self.smallestReliableRadius {
            log.notice("\(redacted: geofence.id) is smaller than the system watches closely: it may report late")
        }
    }

    /// Forgets the geofence `id`, and stops listening when none is left. Says whether it was watched.
    @discardableResult
    private func forget(_ id: String) -> Bool {
        debounceTimers.removeValue(forKey: id)?.cancel()
        trackers[id] = nil
        let wasWatched = watched.removeValue(forKey: id) != nil
        if watched.isEmpty, let listening {
            listening.cancel()
            self.listening = nil
            log.debug("Stopped listening to the system: no geofence is left")
        }
        return wasWatched
    }

    private func startListening() {
        guard listening == nil else { return }
        let updates = source.regionUpdates()
        listening = Task { [weak self] in
            for await update in updates {
                guard let self else { return }
                await self.receive(update)
            }
        }
        log.debug("Listening to the system's region reports")
    }
}
