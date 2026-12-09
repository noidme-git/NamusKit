import CoreLocation
import Foundation
import NamusKitCore
import Synchronization

/// The device's location, through Core Location: the person's permission, live updates (`CLLocationUpdate`) and
/// regions the system watches (`CLMonitor`).
///
/// ```swift
/// let source = SystemLocationSource(activity: .fitness, updatesInBackground: true, log: log)
/// let share = LocationShare(duration: .seconds(3600), precision: .exact, source: source, sender: sender, log: log)
/// ```
///
/// Make one where the app starts and pass it to the kit's services. The app's Info.plist needs a
/// `NSLocationWhenInUseUsageDescription`, and, for geofence events while the app isn't running,
/// `NSLocationAlwaysAndWhenInUseUsageDescription`. To keep following the location in the background on iPhone and
/// iPad, as a live share does, turn on the location background mode and pass `updatesInBackground: true`.
///
/// The regions it watches belong to a Core Location monitor named `monitorName`, which the system keeps across
/// launches: give each source its own name, and make only one source with a name at a time.
public final class SystemLocationSource: LocationSource {
    /// What the person is doing while the app follows their location, so the system can follow it the best way.
    public enum Activity: String, Sendable, Hashable, CaseIterable {
        /// Anything: the system decides.
        case general
        /// Walking, running or cycling.
        case fitness
        /// Driving a car.
        case driving
        /// Travelling by another vehicle, such as a boat or a train.
        case otherVehicle
        /// Flying.
        case flying

        var configuration: CLLocationUpdate.LiveConfiguration {
            switch self {
            case .general: .default
            case .fitness: .fitness
            case .driving: .automotiveNavigation
            case .otherVehicle: .otherNavigation
            case .flying: .airborne
            }
        }
    }

    private struct State {
        var observer: PermissionObserver?
        var latestPermission: LocationPermission?
        var hasAskedForAlways = false
        var permissionWatchers: [UInt64: AsyncStream<LocationPermission>.Continuation] = [:]
        var regionWatchers: [UInt64: AsyncStream<RegionUpdate>.Continuation] = [:]
        var lastID: UInt64 = 0

        mutating func makeID() -> UInt64 {
            lastID += 1
            return lastID
        }
    }

    private let activity: Activity
    private let updatesInBackground: Bool
    private let log: Log
    private let state = Mutex(State())
    private let monitors: MonitorHolder
    /// Works out each permission change in order, off the main thread, where asking whether Location Services are on
    /// can stall the interface.
    private let permissionQueue = DispatchQueue(label: "location-permission", qos: .utility)

    /// Creates a source.
    ///
    /// - Parameters:
    ///   - monitorName: The name of the Core Location monitor that keeps the source's watched regions; unique in the
    ///     app.
    ///   - activity: What the person is doing while the app follows their location; ``Activity/general`` by default.
    ///   - updatesInBackground: Whether location updates go on while the app is in the background, with the system's
    ///     location indicator showing, on iPhone and iPad. The app needs the location background mode.
    ///   - log: Where the source notes what the system does, under the "places.system" category: permission changes,
    ///     updates starting and stopping, regions watched by redacted identifier, and failures. Never where anyone is.
    public init(
        monitorName: String = "places",
        activity: Activity = .general,
        updatesInBackground: Bool = false,
        log: Log = .disabled
    ) {
        var log = log
        log.category = "places.system"
        self.activity = activity
        self.updatesInBackground = updatesInBackground
        self.log = log
        monitors = MonitorHolder(name: monitorName, log: log)
        monitors.onUpdate = { [weak self] update in
            self?.broadcast(update)
        }
    }

    // MARK: Permission

    /// What the person lets the app know now.
    public var permission: LocationPermission {
        get async {
            let observer = await observer()
            let authorization = await observer.authorization
            return Self.permission(authorization, servicesEnabled: CLLocationManager.locationServicesEnabled())
        }
    }

    /// Asks the person for `scope` through Core Location's prompt, if it can still show, and returns what they allow
    /// once they answer. See ``LocationSource/requestPermission(_:)``.
    public func requestPermission(_ scope: LocationPermission.Scope) async -> LocationPermission {
        let before = await permission
        let canAsk = state.withLock { state in
            guard before.canAsk(for: scope, hasAskedForAlways: state.hasAskedForAlways) else { return false }
            if scope == .always {
                state.hasAskedForAlways = true
            }
            return true
        }
        guard canAsk else {
            log.debug("Didn't ask for \(public: scope.rawValue): the system can't ask now")
            return before
        }
        log.info("Asking for location permission \(public: scope.rawValue)")
        let observer = await observer()
        guard before.access == .notDetermined else {
            // Going from while in use to always: the system reports the answer only if it changes the permission.
            await observer.request(scope)
            return before
        }
        let updates = permissionUpdates()
        await observer.request(scope)
        for await permission in updates where permission.access != .notDetermined {
            return permission
        }
        return await self.permission
    }

    /// The present permission, and then each change, as Core Location reports it.
    public func permissionUpdates() -> AsyncStream<LocationPermission> {
        let (stream, continuation) = AsyncStream.makeStream(of: LocationPermission.self)
        let id = state.withLock { $0.makeID() }
        continuation.onTermination = { [weak self] _ in
            self?.state.withLock { _ = $0.permissionWatchers.removeValue(forKey: id) }
        }
        let isKnown = state.withLock { state in
            state.permissionWatchers[id] = continuation
            if let latest = state.latestPermission {
                continuation.yield(latest)
            }
            return state.latestPermission != nil
        }
        if !isKnown {
            // Core Location reports the permission as soon as its manager is made.
            Task { _ = await self.observer() }
        }
        return stream
    }

    // MARK: Location

    /// Follows the device's location with `CLLocationUpdate.liveUpdates` while the stream is iterated, and reports
    /// each change of permission with it.
    public func locationUpdates() -> AsyncStream<LocationUpdate> {
        let (stream, continuation) = AsyncStream.makeStream(of: LocationUpdate.self)
        let permissions = permissionUpdates()
        let activity = activity
        let updatesInBackground = updatesInBackground
        let log = log
        let task = Task {
            await withTaskGroup(of: Void.self) { group in
                group.addTask {
                    var isPresent = true
                    for await permission in permissions {
                        // The first is the permission as it is, not a change.
                        if !isPresent {
                            continuation.yield(.permissionChanged(permission))
                        }
                        isPresent = false
                    }
                }
                group.addTask {
                    await Self.follow(activity, inBackground: updatesInBackground, into: continuation, log: log)
                }
                _ = await group.next()
                group.cancelAll()
            }
            continuation.finish()
        }
        continuation.onTermination = { _ in
            task.cancel()
        }
        return stream
    }

    /// Yields the system's live updates into `continuation` until they end or the task is cancelled.
    private static func follow(
        _ activity: Activity,
        inBackground: Bool,
        into continuation: AsyncStream<LocationUpdate>.Continuation,
        log: Log
    ) async {
        #if os(iOS)
        let session = CLServiceSession(authorization: .whenInUse)
        let backgroundSession = inBackground ? CLBackgroundActivitySession() : nil
        defer {
            session.invalidate()
            backgroundSession?.invalidate()
        }
        #endif
        log.info("Following the location: \(public: activity.rawValue), in the background: \(inBackground)")
        var isUnavailable = false
        var count = 0
        do {
            for try await update in CLLocationUpdate.liveUpdates(activity.configuration) {
                if let location = update.location.flatMap(Location.init(systemLocation:)) {
                    continuation.yield(.location(location))
                    count += 1
                    isUnavailable = false
                } else if update.locationUnavailable, !isUnavailable {
                    continuation.yield(.unavailable)
                    isUnavailable = true
                }
            }
            if Task.isCancelled {
                log.info("Stopped following the location after \(count) locations")
            } else {
                log.warning("The system stopped giving locations after \(count)")
            }
        } catch is CancellationError {
            log.info("Stopped following the location after \(count) locations")
        } catch {
            log.error("The system's location updates failed after \(count) locations: \(error)")
        }
    }

    // MARK: Regions

    /// Has the source's Core Location monitor watch `region` under `identifier`.
    public func startMonitoring(_ region: Region, identifier: String) async {
        let monitor = await monitors.monitor()
        let center = CLLocationCoordinate2D(latitude: region.center.latitude, longitude: region.center.longitude)
        await monitor.add(
            CLMonitor.CircularGeographicCondition(center: center, radius: region.radius.meters),
            identifier: identifier
        )
        log.info("The system is watching \(redacted: identifier)")
    }

    /// Removes the region under `identifier` from the source's Core Location monitor.
    public func stopMonitoring(_ identifier: String) async {
        let monitor = await monitors.monitor()
        await monitor.remove(identifier)
        log.info("The system stopped watching \(redacted: identifier)")
    }

    /// The identifiers in the source's Core Location monitor, which keeps them across launches.
    public var monitoredIdentifiers: Set<String> {
        get async {
            let monitor = await monitors.monitor()
            return Set(await monitor.identifiers)
        }
    }

    /// The events of the source's Core Location monitor, as they come.
    public func regionUpdates() -> AsyncStream<RegionUpdate> {
        let (stream, continuation) = AsyncStream.makeStream(of: RegionUpdate.self)
        let id = state.withLock { $0.makeID() }
        continuation.onTermination = { [weak self] _ in
            self?.state.withLock { _ = $0.regionWatchers.removeValue(forKey: id) }
        }
        state.withLock { $0.regionWatchers[id] = continuation }
        // The monitor reports what happened while the app wasn't running as soon as it's made.
        Task { _ = await self.monitors.monitor() }
        return stream
    }

    // MARK: Inside

    /// The observer of the permission, made on the main actor the first time it's needed.
    private func observer() async -> PermissionObserver {
        if let observer = state.withLock({ $0.observer }) {
            return observer
        }
        return await MainActor.run {
            if let observer = state.withLock({ $0.observer }) {
                return observer
            }
            let observer = PermissionObserver { [weak self] authorization in
                self?.authorizationChanged(authorization)
            }
            state.withLock { $0.observer = observer }
            return observer
        }
    }

    /// Takes a permission Core Location reported, and tells every watcher if it changed.
    private func authorizationChanged(_ authorization: PermissionObserver.Authorization) {
        permissionQueue.async { [weak self] in
            guard let self else { return }
            let permission = Self.permission(
                authorization,
                servicesEnabled: CLLocationManager.locationServicesEnabled()
            )
            let (watchers, isChange) = state.withLock { state in
                guard state.latestPermission != permission else {
                    return ([AsyncStream<LocationPermission>.Continuation](), false)
                }
                let isChange = state.latestPermission != nil
                state.latestPermission = permission
                return (Array(state.permissionWatchers.values), isChange)
            }
            if isChange {
                log.notice("Location permission changed to \(public: permission.logName)")
            }
            for watcher in watchers {
                watcher.yield(permission)
            }
        }
    }

    private func broadcast(_ update: RegionUpdate) {
        let watchers = state.withLock { Array($0.regionWatchers.values) }
        for watcher in watchers {
            watcher.yield(update)
        }
    }

    /// The permission Core Location's `authorization` stands for.
    static func permission(
        _ authorization: PermissionObserver.Authorization,
        servicesEnabled: Bool
    ) -> LocationPermission {
        let access: LocationPermission.Access = switch authorization.status {
        case .notDetermined: .notDetermined
        case .restricted: .restricted
        case .denied: servicesEnabled ? .denied : .servicesOff
        case .authorizedWhenInUse: .granted(.whileInUse)
        case .authorizedAlways: .granted(.always)
        @unknown default: .denied
        }
        let accuracy: LocationPermission.Accuracy = authorization.accuracy == .reducedAccuracy ? .reduced : .full
        return LocationPermission(access: access, accuracy: accuracy)
    }
}

extension Location {
    /// A location from Core Location's, or nil for one Core Location marks invalid.
    init?(systemLocation location: CLLocation) {
        guard location.horizontalAccuracy >= 0,
              let coordinate = Coordinate(
                  latitude: location.coordinate.latitude,
                  longitude: location.coordinate.longitude
              ) else { return nil }
        self.init(coordinate: coordinate, accuracy: .meters(location.horizontalAccuracy), date: location.timestamp)
    }
}

/// Keeps a Core Location manager on the main actor, where it reports the permission.
@MainActor
final class PermissionObserver: NSObject, CLLocationManagerDelegate {
    /// The permission as Core Location reports it.
    struct Authorization: Sendable {
        var status: CLAuthorizationStatus
        var accuracy: CLAccuracyAuthorization
    }

    private let manager = CLLocationManager()
    private let onChange: @Sendable (Authorization) -> Void

    init(onChange: @escaping @Sendable (Authorization) -> Void) {
        self.onChange = onChange
        super.init()
        manager.delegate = self
    }

    var authorization: Authorization {
        Authorization(status: manager.authorizationStatus, accuracy: manager.accuracyAuthorization)
    }

    func request(_ scope: LocationPermission.Scope) {
        switch scope {
        case .whileInUse: manager.requestWhenInUseAuthorization()
        case .always: manager.requestAlwaysAuthorization()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        onChange(Authorization(status: manager.authorizationStatus, accuracy: manager.accuracyAuthorization))
    }
}

/// Makes the source's Core Location monitor once, and passes on its events.
final class MonitorHolder: Sendable {
    private struct State {
        var making: Task<CLMonitor, Never>?
        var listening: Task<Void, Never>?
        var onUpdate: (@Sendable (RegionUpdate) -> Void)?
    }

    private let name: String
    private let log: Log
    private let state = Mutex(State())

    init(name: String, log: Log) {
        self.name = name
        self.log = log
    }

    deinit {
        state.withLock { state in
            state.listening?.cancel()
        }
    }

    /// Where the monitor's events go.
    var onUpdate: (@Sendable (RegionUpdate) -> Void)? {
        get { state.withLock { $0.onUpdate } }
        set { state.withLock { $0.onUpdate = newValue } }
    }

    /// The monitor, made the first time it's needed, with a task passing on its events.
    func monitor() async -> CLMonitor {
        let (making, isNew) = state.withLock { state -> (Task<CLMonitor, Never>, Bool) in
            if let making = state.making {
                return (making, false)
            }
            let name = name
            let making = Task { await CLMonitor(name) }
            state.making = making
            return (making, true)
        }
        let monitor = await making.value
        if isNew {
            listen(to: monitor)
        }
        return monitor
    }

    private func listen(to monitor: CLMonitor) {
        let log = log
        let task = Task { [weak self] in
            do {
                for try await event in await monitor.events {
                    Self.note(event, in: log)
                    self?.onUpdate?(RegionUpdate(event))
                }
            } catch {
                log.error("The system's region events failed: \(error)")
            }
        }
        state.withLock { $0.listening = task }
    }

    /// Logs what an event says about the system's watching, never where.
    private static func note(_ event: CLMonitor.Event, in log: Log) {
        if event.authorizationDenied || event.authorizationDeniedGlobally || event.authorizationRestricted {
            log.warning("The system can't watch \(redacted: event.identifier): location isn't allowed")
        }
        if event.insufficientlyInUse {
            log.warning("The system can't watch \(redacted: event.identifier): the app isn't in use")
        }
        if event.accuracyLimited {
            log.warning("The system can't watch \(redacted: event.identifier): Precise Location is off")
        }
        if event.conditionLimitExceeded {
            log.error("The system can't watch \(redacted: event.identifier): too many regions are watched")
        }
        if event.conditionUnsupported {
            log.error("The system can't watch \(redacted: event.identifier) on this device")
        }
        if event.persistenceUnavailable {
            log.warning("The system can't keep \(redacted: event.identifier) across launches now")
        }
    }
}

extension RegionUpdate {
    /// What a Core Location monitor's event says.
    init(_ event: CLMonitor.Event) {
        let state: RegionState = switch event.state {
        case .satisfied: .inside
        case .unsatisfied: .outside
        default: .unknown
        }
        self.init(identifier: event.identifier, state: state, date: event.date)
    }
}
