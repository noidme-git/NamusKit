import Foundation
import NamusKitCore
import NamusKitPlaces
import NamusKitTesting
import Synchronization
import Testing
@testable import NamusKitPlacesUI

/// A screen that goes away while its model reads the permission leaves the model idle: it neither follows the
/// permission nor looks for the location once the reading ends.
@MainActor
@Suite("A model stopped while it starts", .timeLimit(.minutes(1)))
struct StopWhileStartingTests {
    let world = World()

    @Test("A picker stopped while it reads the permission neither follows it nor finds the location")
    func picker() async {
        world.report(Spot.home)
        let source = HeldPermissionSource(world.source)
        let picker = PlacePickerModel(
            source: source,
            search: ScriptedPlaceSearch(["": [.cafe]]),
            clock: world.clock,
            now: world.now,
            log: world.log
        )
        let start = Task { await picker.start() }
        await source.waitUntilReading()
        picker.stop()
        source.release()
        await start.value
        #expect(source.streamsOpened == 0)
        #expect(picker.currentLocation == nil)
        #expect(picker.places.isEmpty)
        #expect(picker.isLocating == false)
        #expect(world.logged(.debug, "places-ui.picker", "Went away while the permission was read"))
    }

    @Test("Nearby channels stopped while they read the permission neither follow it nor find the channels")
    func channels() async {
        world.report(Spot.home)
        let source = HeldPermissionSource(world.source)
        let model = NearbyChannelsModel(source: source, clock: world.clock, now: world.now, log: world.log)
        let start = Task { await model.start() }
        await source.waitUntilReading()
        model.stop()
        source.release()
        await start.value
        #expect(source.streamsOpened == 0)
        #expect(model.channels.isEmpty)
        #expect(model.isLocating == false)
        #expect(world.logged(.debug, "places-ui.channels", "Went away while the permission was read"))
    }
}

/// A scripted source whose permission, when read, waits until the test lets it go; it counts the permission and
/// location streams a model opens.
private final class HeldPermissionSource: LocationSource {
    private let source: ScriptedLocationSource
    private let reading = AsyncStream.makeStream(of: Void.self)
    private let released = AsyncStream.makeStream(of: Void.self)
    private let opened = Mutex(0)

    init(_ source: ScriptedLocationSource) {
        self.source = source
    }

    /// How many permission and location streams were opened.
    var streamsOpened: Int {
        opened.withLock { $0 }
    }

    /// Returns once the permission is being read.
    func waitUntilReading() async {
        for await _ in reading.stream { return }
    }

    /// Lets the permission reading end.
    func release() {
        released.continuation.finish()
    }

    var authorization: LocationAuthorization {
        get async {
            reading.continuation.yield()
            for await _ in released.stream {}
            return await source.authorization
        }
    }

    func requestAuthorization(_ scope: LocationAuthorization.Scope) async -> LocationAuthorization {
        await source.requestAuthorization(scope)
    }

    func authorizationUpdates() -> AsyncStream<LocationAuthorization> {
        opened.withLock { $0 += 1 }
        return source.authorizationUpdates()
    }

    func locationUpdates() -> AsyncStream<LocationUpdate> {
        opened.withLock { $0 += 1 }
        return source.locationUpdates()
    }

    func startMonitoring(_ region: Region, identifier: String) async {
        await source.startMonitoring(region, identifier: identifier)
    }

    func stopMonitoring(_ identifier: String) async {
        await source.stopMonitoring(identifier)
    }

    var monitoredRegions: [String: MonitoredRegion] {
        get async { await source.monitoredRegions }
    }

    func regionUpdates() -> AsyncStream<RegionUpdate> {
        source.regionUpdates()
    }
}
