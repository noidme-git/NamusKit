import CoreLocation
import Foundation

/// The device's Core Location behind the ``LocationSystem`` seam: a `CLLocationManager` for the permission,
/// `CLLocationUpdate.liveUpdates` for the location and a `CLMonitor` for regions, each turned into the kit's values.
struct CoreLocationSystem: LocationSystem {
    var servicesEnabled: Bool {
        CLLocationManager.locationServicesEnabled()
    }

    @MainActor
    func makePermissionManager(onChange: @escaping @Sendable (SystemAuthorization) -> Void) -> any PermissionManager {
        AuthorizationObserver(onChange: onChange)
    }

    func liveUpdates(
        _ configuration: sending CLLocationUpdate.LiveConfiguration,
        inBackground: Bool
    ) -> AsyncThrowingStream<LiveUpdate, any Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: LiveUpdate.self, throwing: (any Error).self)
        let task = Task {
            #if os(iOS)
            // Held while the updates run: what lets them go on while the app is in use, and in the background.
            let session = CLServiceSession(authorization: .whenInUse)
            let backgroundSession = inBackground ? CLBackgroundActivitySession() : nil
            defer {
                session.invalidate()
                backgroundSession?.invalidate()
            }
            #endif
            do {
                for try await update in CLLocationUpdate.liveUpdates(configuration) {
                    continuation.yield(LiveUpdate(
                        location: update.location.flatMap(Location.init(systemLocation:)),
                        diagnostics: SystemDiagnostics(update)
                    ))
                }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        continuation.onTermination = { _ in
            task.cancel()
        }
        return stream
    }

    func makeMonitor(named name: String) async -> any RegionMonitor {
        CoreLocationMonitor(monitor: await CLMonitor(name))
    }
}

/// Keeps a Core Location manager on the main actor, where it reports the permission: as soon as it's made, and at
/// each change.
@MainActor
final class AuthorizationObserver: NSObject, CLLocationManagerDelegate, PermissionManager {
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

/// A Core Location monitor behind the ``RegionMonitor`` seam, watching circles.
struct CoreLocationMonitor: RegionMonitor {
    let monitor: CLMonitor

    func add(_ region: Region, identifier: String) async {
        let center = CLLocationCoordinate2D(latitude: region.center.latitude, longitude: region.center.longitude)
        await monitor.add(
            CLMonitor.CircularGeographicCondition(center: center, radius: region.radius.meters),
            identifier: identifier
        )
    }

    func remove(_ identifier: String) async {
        await monitor.remove(identifier)
    }

    var regions: [String: MonitoredRegion?] {
        get async {
            var regions: [String: MonitoredRegion?] = [:]
            for identifier in await monitor.identifiers {
                guard let record = await monitor.record(for: identifier) else { continue }
                regions.updateValue(MonitoredRegion(record), forKey: identifier)
            }
            return regions
        }
    }

    func events() async -> AsyncThrowingStream<RegionEvent, any Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: RegionEvent.self, throwing: (any Error).self)
        let monitor = monitor
        let task = Task {
            do {
                for try await event in await monitor.events {
                    continuation.yield(RegionEvent(update: RegionUpdate(event), diagnostics: SystemDiagnostics(event)))
                }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        continuation.onTermination = { _ in
            task.cancel()
        }
        return stream
    }
}
