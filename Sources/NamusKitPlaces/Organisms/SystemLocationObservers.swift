import CoreLocation
import Foundation
import NamusKitCore
import Synchronization

/// Keeps a Core Location manager on the main actor, where it reports the permission.
@MainActor
final class AuthorizationObserver: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private let onChange: @Sendable (SystemAuthorization) -> Void

    init(onChange: @escaping @Sendable (SystemAuthorization) -> Void) {
        self.onChange = onChange
        super.init()
        manager.delegate = self
    }

    var authorization: SystemAuthorization {
        SystemAuthorization(status: manager.authorizationStatus, accuracy: manager.accuracyAuthorization)
    }

    func request(_ scope: LocationAuthorization.Scope) {
        switch scope {
        case .whileInUse: manager.requestWhenInUseAuthorization()
        case .always: manager.requestAlwaysAuthorization()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        onChange(SystemAuthorization(status: manager.authorizationStatus, accuracy: manager.accuracyAuthorization))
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
