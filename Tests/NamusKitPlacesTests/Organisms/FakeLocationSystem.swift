import CoreLocation
import Foundation
import Synchronization
import Testing
@testable import NamusKitPlaces

/// Core Location as a test scripts it: a permission the test changes, and the answer the person gives when asked; live
/// updates the test yields and ends; and a region monitor whose kept regions and events the test sets. What the source
/// asked of it is kept for the test to check.
final class FakeLocationSystem: LocationSystem {
    struct State {
        var authorization: SystemAuthorization
        /// The permission the person gives when the prompt shows; nil to leave it for the test to change.
        var answer: SystemAuthorization?
        var servicesEnabled: Bool
        var managers: [@Sendable (SystemAuthorization) -> Void] = []
        var requests: [LocationAuthorization.Scope] = []
        /// The names of the configurations live updates were asked with, such as "fitness".
        var configurations: [String] = []
        var live: AsyncThrowingStream<LiveUpdate, any Error>.Continuation?
        var monitorNames: [String] = []
        var kept: [String: MonitoredRegion?] = [:]
        var added: [String: Region] = [:]
        var removed: [String] = []
        var events: AsyncThrowingStream<RegionEvent, any Error>.Continuation?

        /// Whether live updates are under way: asked for, and not yet ended or stopped by their reader.
        var isFollowing: Bool {
            live != nil
        }
    }

    let state: Mutex<State>

    init(authorization: SystemAuthorization, answer: SystemAuthorization? = nil, servicesEnabled: Bool = true) {
        state = Mutex(State(authorization: authorization, answer: answer, servicesEnabled: servicesEnabled))
    }

    /// Returns once `condition` holds, letting other tasks run in between, or records an issue and returns when the
    /// test is cancelled first, as at its time limit.
    func waitUntil(_ condition: (State) -> Bool, sourceLocation: SourceLocation = #_sourceLocation) async {
        while !state.withLock({ condition($0) }) {
            if Task.isCancelled {
                Issue.record("Gave up waiting: the test was cancelled", sourceLocation: sourceLocation)
                return
            }
            await Task.yield()
        }
    }

    // MARK: Permission

    var servicesEnabled: Bool {
        state.withLock { $0.servicesEnabled }
    }

    /// The scopes the source showed the prompt for, in order.
    var requests: [LocationAuthorization.Scope] {
        state.withLock { $0.requests }
    }

    @MainActor
    func makePermissionManager(onChange: @escaping @Sendable (SystemAuthorization) -> Void) -> any PermissionManager {
        // Core Location's manager reports the permission as soon as it's made. Reporting it under the lock that adds
        // the manager puts it ahead of any change: once `managers` isn't empty, the present permission is reported.
        state.withLock { state in
            onChange(state.authorization)
            state.managers.append(onChange)
        }
        return FakePermissionManager(system: self)
    }

    /// Sets the permission and reports it to every manager, as when the person changes it in Settings.
    func change(to authorization: SystemAuthorization) {
        let managers = state.withLock { state in
            state.authorization = authorization
            return state.managers
        }
        for onChange in managers {
            onChange(authorization)
        }
    }

    /// Shows the prompt: the person gives the scripted answer, if there is one.
    fileprivate func request(_ scope: LocationAuthorization.Scope) {
        let answer = state.withLock { state in
            state.requests.append(scope)
            return state.answer
        }
        if let answer {
            change(to: answer)
        }
    }

    // MARK: Location

    func liveUpdates(
        _ configuration: sending CLLocationUpdate.LiveConfiguration,
        inBackground: Bool
    ) -> AsyncThrowingStream<LiveUpdate, any Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: LiveUpdate.self, throwing: (any Error).self)
        continuation.onTermination = { [weak self] _ in
            self?.state.withLock { $0.live = nil }
        }
        let name = "\(configuration)"
        state.withLock { state in
            state.configurations.append(name)
            state.live = continuation
        }
        return stream
    }

    /// Gives the source one live update.
    func yield(_ update: LiveUpdate) {
        state.withLock { $0.live }?.yield(update)
    }

    /// Stops giving live updates for good, as the system does when it can't go on.
    func endLiveUpdates() {
        state.withLock { $0.live }?.finish()
    }

    // MARK: Regions

    func makeMonitor(named name: String) async -> any RegionMonitor {
        state.withLock { $0.monitorNames.append(name) }
        return FakeRegionMonitor(system: self)
    }

    /// Has the monitor keep `regions`, as after an earlier launch: nil for one that isn't a circle.
    func keep(_ regions: [String: MonitoredRegion?]) {
        state.withLock { $0.kept = regions }
    }

    /// Gives the monitor's listener one event.
    func report(_ event: RegionEvent) {
        state.withLock { $0.events }?.yield(event)
    }
}

/// The permission manager a ``FakeLocationSystem`` makes.
@MainActor
final class FakePermissionManager: PermissionManager {
    private let system: FakeLocationSystem

    init(system: FakeLocationSystem) {
        self.system = system
    }

    var authorization: SystemAuthorization {
        system.state.withLock { $0.authorization }
    }

    func request(_ scope: LocationAuthorization.Scope) {
        system.request(scope)
    }
}

/// The region monitor a ``FakeLocationSystem`` makes.
struct FakeRegionMonitor: RegionMonitor {
    let system: FakeLocationSystem

    func add(_ region: Region, identifier: String) async {
        system.state.withLock { $0.added[identifier] = region }
    }

    func remove(_ identifier: String) async {
        system.state.withLock { $0.removed.append(identifier) }
    }

    var regions: [String: MonitoredRegion?] {
        get async { system.state.withLock { $0.kept } }
    }

    func events() async -> AsyncThrowingStream<RegionEvent, any Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: RegionEvent.self, throwing: (any Error).self)
        system.state.withLock { $0.events = continuation }
        return stream
    }
}
