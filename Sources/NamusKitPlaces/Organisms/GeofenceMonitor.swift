import Foundation
import NamusKitCore

/// Tells the app when the device enters or leaves its geofences, once each crossing has lasted, across launches.
///
/// ```swift
/// let monitor = GeofenceMonitor(source: SystemLocationSource(log: log), store: settings, log: log)
/// try await monitor.replaceAll(with: savedGeofences)   // early at every launch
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
/// an edge. Call ``replaceAll(with:)`` early at every launch: it takes back each geofence the system still watches,
/// with the side the system kept, instead of starting it over, and hears the reports the system passes on as the app
/// first asks, the crossing that woke it among them. A crossing from a side taken back counts at once, without the
/// debounce: the system has filtered it already, and the app may have only seconds before it's suspended again. The
/// monitor keeps the side it last told the app of in its store, so a crossing made while the app wasn't running is
/// told once, after the relaunch, however the system hands it over.
///
/// Changes run one at a time, in the order they're asked for: ``add(_:assuming:)``, ``remove(_:)`` and
/// ``replaceAll(with:)`` each wait for the ones asked for before to finish, so each starts from the geofences the last
/// one left, and the monitor listens to the system exactly while it watches a geofence.
///
/// A monitor owns every region its source watches: ``replaceAll(with:)`` stops any it wasn't given. Give each monitor
/// a source of its own, such as a ``SystemLocationSource`` with its own `monitorName`, and a store key of its own.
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
    private let store: any KeyValueStore
    private let key: String
    private let stopwatch: Stopwatch
    private let log: Log
    private var watched: [String: Geofence] = [:]
    private var trackers: [String: RegionTracker] = [:]
    private var debounceTimers: [String: Task<Void, Never>] = [:]
    private var listening: Task<Void, Never>?
    /// The latest report for each region the source watches that this monitor doesn't yet, for when it takes the
    /// region back: the system passes on what it holds as soon as the app first asks about its regions.
    private var unclaimed: [String: RegionUpdate] = [:]
    /// The side of each geofence the app was last told of, as kept in the store.
    private var told: [String: RegionState]
    /// Whether an add, a remove or a replacement is under way: they run one at a time.
    private var isChanging = false
    /// The changes waiting for the one under way to finish, in the order they were asked for.
    private var waitingChanges: [CheckedContinuation<Void, Never>] = []

    /// The smallest radius the system watches as given; it watches a smaller region as if it were this one.
    static let smallestReliableRadius = Distance.meters(100)

    /// Creates a monitor.
    ///
    /// - Parameters:
    ///   - source: Where the system's reports come from: ``SystemLocationSource`` in the app. The monitor owns every
    ///     region it watches.
    ///   - store: Where the monitor keeps the side of each geofence it last told the app of, across launches. It holds
    ///     geofence identifiers, which can name places: use a store on the device, never one that syncs.
    ///   - key: The key the sides are kept under; one of its own for each monitor.
    ///   - debounce: How long the device must stay on a new side for it to count; 30 seconds by default.
    ///   - limit: The most geofences watched at once; 20 by default. Lower it when other parts of the app watch
    ///     regions too.
    ///   - clock: The clock the debounce runs on.
    ///   - log: Where the monitor notes what it does, under the "places.geofences" category: geofences watched, taken
    ///     back and no longer watched, crossings and those dropped, by redacted identifier. Never where anyone or any
    ///     place is.
    public init(
        source: any LocationSource,
        store: any KeyValueStore,
        key: String = "places.geofence-sides",
        debounce: Duration = .seconds(30),
        limit: Int = 20,
        clock: some Clock<Duration> = ContinuousClock(),
        log: Log = .disabled
    ) {
        var log = log
        log.category = "places.geofences"
        self.source = source
        self.store = store
        self.key = key
        self.debounce = max(debounce, .zero)
        self.limit = limit
        stopwatch = Stopwatch(clock)
        self.log = log
        told = Self.loadSides(from: store, key: key, log: log)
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
    /// When the system still watches the same region under the geofence's identifier, as after a relaunch, the
    /// monitor takes it back with the side the system kept, and `state` doesn't count. To take back every geofence
    /// at a launch, and stop the ones no longer wanted, call ``replaceAll(with:)`` instead.
    ///
    /// - Parameters:
    ///   - geofence: The geofence to watch.
    ///   - state: The side to take the device to be on: unknown by default, so the first side the system reports is
    ///     learned quietly. Pass ``RegionState/outside`` to hear an entry when the device turns out to be inside.
    /// - Throws: ``PlacesError/tooManyGeofences(limit:)`` when the monitor already watches ``limit`` others.
    public func add(_ geofence: Geofence, assuming state: RegionState = .unknown) async throws(PlacesError) {
        await beginChange()
        defer { endChange() }
        let isWatched = watched[geofence.id] != nil
        guard isWatched || watched.count < limit else {
            log.warning("Didn't watch \(redacted: geofence.id): \(limit) geofences are watched already")
            throw .tooManyGeofences(limit: limit)
        }
        // Listening first, so the reports the system passes on as it's first asked reach the monitor.
        startListening()
        if !isWatched, let kept = await source.monitoredRegions[geofence.id], kept.region == geofence.region {
            takeBack(geofence, kept: kept)
            return
        }
        watch(geofence, assuming: state)
        await source.startMonitoring(geofence.region, identifier: geofence.id)
    }

    /// Stops watching the geofence `id`, here and in the system. When this monitor doesn't watch it, it only asks the
    /// system to stop, for a region left from an earlier launch.
    public func remove(_ id: String) async {
        await beginChange()
        defer { endChange() }
        if forget(id) {
            log.info("Stopped watching \(redacted: id); \(watched.count) left")
            stopListeningIfIdle()
        } else {
            log.debug("Asked the system to stop watching \(redacted: id), which this monitor didn't watch")
        }
        await source.stopMonitoring(id)
    }

    /// Watches exactly `geofences`: takes back the ones the system still watches from an earlier launch, adds the new
    /// ones, replaces the changed ones and stops the rest, including any other region the source watches. A geofence
    /// that hasn't changed keeps its side.
    ///
    /// - Parameter geofences: The geofences to watch. Of two with one identifier, the later one counts.
    /// - Throws: ``PlacesError/tooManyGeofences(limit:)`` when there are more than ``limit``; then nothing changes.
    public func replaceAll(with geofences: [Geofence]) async throws(PlacesError) {
        let wanted = Dictionary(geofences.map { ($0.id, $0) }, uniquingKeysWith: { _, later in later })
        guard wanted.count <= limit else {
            log.warning("Didn't replace the geofences: \(wanted.count) is more than \(limit)")
            throw .tooManyGeofences(limit: limit)
        }
        await beginChange()
        defer { endChange() }
        // Listening first, so the reports the system passes on as it's first asked reach the monitor.
        startListening()
        let kept = await source.monitoredRegions
        let unwanted = Set(kept.keys).union(watched.keys).subtracting(wanted.keys)
        for id in unwanted.sorted() {
            forget(id)
            await source.stopMonitoring(id)
        }
        var added = 0
        var takenBack = 0
        for geofence in wanted.values.sorted(by: { $0.id < $1.id }) {
            let isWatched = watched[geofence.id] == geofence
            if isWatched, kept[geofence.id] != nil {
                continue
            }
            if !isWatched, let region = kept[geofence.id], region.region == geofence.region {
                takeBack(geofence, kept: region)
                takenBack += 1
            } else {
                watch(geofence, assuming: .unknown)
                await source.startMonitoring(geofence.region, identifier: geofence.id)
                added += 1
            }
        }
        stopListeningIfIdle()
        let count = wanted.count
        log.info(
            "Replaced the geofences: \(added) anew, \(takenBack) taken back, \(unwanted.count) stopped, \(count) in all"
        )
    }

    // MARK: The system's reports

    private func receive(_ update: RegionUpdate) {
        let id = update.identifier
        guard var tracker = trackers[id] else {
            unclaimed[id] = update
            log.debug("Kept a report for \(redacted: id), which this monitor doesn't watch yet")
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
        case .settled(let generation):
            debounceTimers.removeValue(forKey: id)?.cancel()
            log.debug("Counted a crossing of \(redacted: id) at once: the system kept watching it")
            confirm(id, generation: generation)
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
            remember(tracker.confirmed, for: id)
            eventsContinuation.yield(Event(geofenceID: id, crossing: crossing, date: date))
        case .learned(let state):
            debounceTimers[id] = nil
            log.debug("Learned the device is \(public: state.rawValue) \(redacted: id)")
            remember(state, for: id)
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

    /// Keeps `geofence` with a fresh tracker, as the system starts watching it over.
    private func watch(_ geofence: Geofence, assuming state: RegionState) {
        let isReplacing = watched[geofence.id] != nil
        watched[geofence.id] = geofence
        trackers[geofence.id] = RegionTracker(assuming: state)
        debounceTimers.removeValue(forKey: geofence.id)?.cancel()
        // The system starts the region over, so what it said about it before, and what the app was told, are past.
        unclaimed[geofence.id] = nil
        remember(nil, for: geofence.id)
        let verb: StaticString = isReplacing ? "Replaced" : "Watching"
        let count = watched.count
        log.info("\(public: verb) \(redacted: geofence.id), assuming \(public: state.rawValue); \(count) of \(limit)")
        if geofence.region.radius < Self.smallestReliableRadius {
            log.notice("\(redacted: geofence.id) is smaller than the system watches closely: it may report late")
        }
    }

    /// Keeps `geofence`, which the system still watches as `kept`, without starting it over: from the side the app
    /// was last told of, or else the one the system kept. When the system's side differs from the one the app was
    /// told of, the device crossed while the app wasn't running, and the crossing counts now; a report the system
    /// passed on before the geofence was taken back counts after it.
    private func takeBack(_ geofence: Geofence, kept: MonitoredRegion) {
        let id = geofence.id
        watched[id] = geofence
        let lastTold = told[id]
        trackers[id] = RegionTracker(takenBackAt: lastTold ?? kept.state)
        let state = kept.state.rawValue
        log.info("Took back \(redacted: id), \(public: state) when the system last said; \(watched.count) of \(limit)")
        if let lastTold, lastTold != kept.state, kept.state != .unknown, let date = kept.date {
            log.info("The device crossed \(redacted: id) while the app wasn't running")
            receive(RegionUpdate(identifier: id, state: kept.state, date: date))
        }
        if let report = unclaimed.removeValue(forKey: id) {
            log.debug("Passing on a report for \(redacted: id) that came before it was taken back")
            receive(report)
        }
    }

    /// Forgets the geofence `id`. Says whether it was watched.
    @discardableResult
    private func forget(_ id: String) -> Bool {
        debounceTimers.removeValue(forKey: id)?.cancel()
        trackers[id] = nil
        unclaimed[id] = nil
        remember(nil, for: id)
        return watched.removeValue(forKey: id) != nil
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

    /// Stops listening to the system when no geofence is watched.
    private func stopListeningIfIdle() {
        guard watched.isEmpty, let listening else { return }
        listening.cancel()
        self.listening = nil
        unclaimed = [:]
        log.debug("Stopped listening to the system: no geofence is left")
    }
}

// The sides the app was told of, kept in the store across launches.
extension GeofenceMonitor {
    /// Keeps `state` as the side of `id` the app was last told of, or forgets it for nil.
    private func remember(_ state: RegionState?, for id: String) {
        guard told[id] != state else { return }
        told[id] = state
        // A dictionary of strings always encodes.
        if let data = try? JSONEncoder().encode(told) {
            store.save(data, to: key)
        }
    }

    private static func loadSides(from store: any KeyValueStore, key: String, log: Log) -> [String: RegionState] {
        guard let data = store.load(key) else { return [:] }
        do {
            let sides = try JSONDecoder().decode([String: RegionState].self, from: data)
            log.debug("Read the sides the app was told of: \(sides.count)")
            return sides
        } catch {
            log.warning("Couldn't read the sides of the geofences kept before, so starting without them: \(error)")
            return [:]
        }
    }
}

// Changes, one at a time.
extension GeofenceMonitor {
    /// Waits for the changes asked for before this one to finish, then holds the turn until ``endChange()``.
    private func beginChange() async {
        guard isChanging else {
            isChanging = true
            return
        }
        log.debug("Waiting for an earlier change to the geofences to finish")
        await withCheckedContinuation { waitingChanges.append($0) }
    }

    /// Hands the turn to the change that has waited longest, or frees it when none waits.
    private func endChange() {
        guard waitingChanges.isEmpty else {
            waitingChanges.removeFirst().resume()
            return
        }
        isChanging = false
    }
}
