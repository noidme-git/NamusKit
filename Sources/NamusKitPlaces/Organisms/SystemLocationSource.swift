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
/// launches: give each source its own name, and make only one source with a name at a time. A ``GeofenceMonitor``
/// owns every region of the source it's given, so give each monitor a source of its own.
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
        var observer: (any PermissionManager)?
        var latestAuthorization: LocationAuthorization?
        var hasAskedForAlways = false
        var authorizationWatchers: [UInt64: AsyncStream<LocationAuthorization>.Continuation] = [:]
        var regionWatchers: [UInt64: AsyncStream<RegionUpdate>.Continuation] = [:]
        var lastID: UInt64 = 0

        mutating func makeID() -> UInt64 {
            lastID += 1
            return lastID
        }
    }

    private let system: any LocationSystem
    private let activity: Activity
    private let updatesInBackground: Bool
    private let log: Log
    private let state = Mutex(State())
    private let monitors: MonitorHolder
    /// Works out each permission change in order, off the main thread, where asking whether Location Services are on
    /// can stall the interface.
    private let authorizationQueue = DispatchQueue(label: "location-authorization", qos: .utility)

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
    public convenience init(
        monitorName: String = "places",
        activity: Activity = .general,
        updatesInBackground: Bool = false,
        log: Log = .disabled
    ) {
        self.init(
            system: CoreLocationSystem(),
            monitorName: monitorName,
            activity: activity,
            updatesInBackground: updatesInBackground,
            log: log
        )
    }

    /// A source over `system`, as ``init(monitorName:activity:updatesInBackground:log:)`` makes over Core Location.
    init(
        system: any LocationSystem,
        monitorName: String = "places",
        activity: Activity = .general,
        updatesInBackground: Bool = false,
        log: Log = .disabled
    ) {
        var log = log
        log.category = "places.system"
        self.system = system
        self.activity = activity
        self.updatesInBackground = updatesInBackground
        self.log = log
        monitors = MonitorHolder(system: system, name: monitorName, log: log)
        monitors.onUpdate = { [weak self] update in
            self?.broadcast(update)
        }
    }

    // MARK: Permission

    /// What the person lets the app know now.
    public var authorization: LocationAuthorization {
        get async {
            let observer = await observer()
            let authorization = await observer.authorization
            return LocationAuthorization(authorization, servicesEnabled: system.servicesEnabled)
        }
    }

    /// Asks the person for `scope` through Core Location's prompt, if it can still show, and returns what they allow
    /// once they answer. See ``LocationSource/requestAuthorization(_:)``.
    public func requestAuthorization(_ scope: LocationAuthorization.Scope) async -> LocationAuthorization {
        let before = await authorization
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
        let updates = authorizationUpdates()
        await observer.request(scope)
        for await authorization in updates where authorization.access != .notDetermined {
            return authorization
        }
        return await self.authorization
    }

    /// The present permission, and then each change, as Core Location reports it.
    public func authorizationUpdates() -> AsyncStream<LocationAuthorization> {
        let (stream, continuation) = AsyncStream.makeStream(of: LocationAuthorization.self)
        let id = state.withLock { $0.makeID() }
        continuation.onTermination = { [weak self] _ in
            self?.state.withLock { _ = $0.authorizationWatchers.removeValue(forKey: id) }
        }
        let isKnown = state.withLock { state in
            state.authorizationWatchers[id] = continuation
            if let latest = state.latestAuthorization {
                continuation.yield(latest)
            }
            return state.latestAuthorization != nil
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
        let authorizations = authorizationUpdates()
        let system = system
        let activity = activity
        let updatesInBackground = updatesInBackground
        let log = log
        let task = Task {
            await withTaskGroup(of: Void.self) { group in
                group.addTask {
                    var isPresent = true
                    for await authorization in authorizations {
                        // The first is the permission as it is, not a change.
                        if !isPresent {
                            continuation.yield(.authorizationChanged(authorization))
                        }
                        isPresent = false
                    }
                }
                group.addTask {
                    log.info("""
                        Following the location: \(public: activity.rawValue), in the background: \(updatesInBackground)
                        """)
                    let updates = system.liveUpdates(activity.configuration, inBackground: updatesInBackground)
                    await Self.follow(updates, into: continuation, log: log)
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

    // MARK: Regions

    /// Has the source's Core Location monitor watch `region` under `identifier`.
    public func startMonitoring(_ region: Region, identifier: String) async {
        let monitor = await monitors.monitor()
        await monitor.add(region, identifier: identifier)
        log.info("The system is watching \(redacted: identifier)")
    }

    /// Removes the region under `identifier` from the source's Core Location monitor.
    public func stopMonitoring(_ identifier: String) async {
        let monitor = await monitors.monitor()
        await monitor.remove(identifier)
        log.info("The system stopped watching \(redacted: identifier)")
    }

    /// The regions in the source's Core Location monitor, which keeps them across launches, each with the state of
    /// the monitor's last event for it. A condition that isn't a circle, which only another user of the monitor's name
    /// could have added, is left out.
    public var monitoredRegions: [String: MonitoredRegion] {
        get async {
            let monitor = await monitors.monitor()
            let kept = await monitor.regions
            var regions: [String: MonitoredRegion] = [:]
            for identifier in kept.keys.sorted() {
                guard let region = kept[identifier] ?? nil else {
                    log.warning("Left out \(redacted: identifier): the system doesn't watch it as a circle")
                    continue
                }
                regions[identifier] = region
            }
            log.debug("The system is watching \(regions.count) regions for this source")
            return regions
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

    /// The manager of the permission, made on the main actor the first time it's needed.
    private func observer() async -> any PermissionManager {
        if let observer = state.withLock({ $0.observer }) {
            return observer
        }
        let system = system
        return await MainActor.run {
            if let observer = state.withLock({ $0.observer }) {
                return observer
            }
            let observer = system.makePermissionManager { [weak self] authorization in
                self?.authorizationChanged(authorization)
            }
            state.withLock { $0.observer = observer }
            return observer
        }
    }

    /// Takes a permission Core Location reported, and tells every watcher if it changed.
    private func authorizationChanged(_ authorization: SystemAuthorization) {
        authorizationQueue.async { [weak self] in
            guard let self else { return }
            let authorization = LocationAuthorization(authorization, servicesEnabled: system.servicesEnabled)
            let (watchers, isChange) = state.withLock { state in
                guard state.latestAuthorization != authorization else {
                    return ([AsyncStream<LocationAuthorization>.Continuation](), false)
                }
                let isChange = state.latestAuthorization != nil
                state.latestAuthorization = authorization
                return (Array(state.authorizationWatchers.values), isChange)
            }
            if isChange {
                log.notice("Location permission changed to \(public: authorization.logName)")
            }
            for watcher in watchers {
                watcher.yield(authorization)
            }
        }
    }

    private func broadcast(_ update: RegionUpdate) {
        let watchers = state.withLock { Array($0.regionWatchers.values) }
        for watcher in watchers {
            watcher.yield(update)
        }
    }
}

// Following the location: the system's live updates, and what it says about them.
extension SystemLocationSource {
    /// Yields the system's live `updates` into `continuation` until they end or the task is cancelled: each location,
    /// and once while none comes for a reason the system gives, ``LocationUpdate/unavailable``.
    private static func follow(
        _ updates: AsyncThrowingStream<LiveUpdate, any Error>,
        into continuation: AsyncStream<LocationUpdate>.Continuation,
        log: Log
    ) async {
        var isUnavailable = false
        var diagnostics: SystemDiagnostics = []
        var count = 0
        do {
            for try await update in updates {
                let latest = update.diagnostics
                Self.note(latest, after: diagnostics, in: log)
                diagnostics = latest
                if let location = update.location {
                    continuation.yield(.location(location))
                    count += 1
                    isUnavailable = false
                } else if !latest.isDisjoint(with: .blockingUpdates), !isUnavailable {
                    // No location, and none comes until this changes: as when the device can't tell where it is.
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

    /// Logs each flag the system set or cleared on its live updates since `previous`: at warning for those that keep
    /// locations from coming, notice when Precise Location is off, and debug for the rest, such as the device being
    /// still.
    static func note(_ diagnostics: SystemDiagnostics, after previous: SystemDiagnostics, in log: Log) {
        for description in SystemDiagnostics.descriptions {
            let flag = description.flag
            if diagnostics.contains(flag), !previous.contains(flag) {
                let level: LogLevel = if SystemDiagnostics.blockingUpdates.contains(flag) {
                    flag == .locationUnavailable ? .debug : .warning
                } else {
                    flag == .accuracyLimited ? .notice : .debug
                }
                log.write("Location updates: \(public: description.name), \(public: description.meaning)", at: level)
            } else if previous.contains(flag), !diagnostics.contains(flag) {
                log.debug("Location updates: \(public: description.name) no longer")
            }
        }
    }
}
