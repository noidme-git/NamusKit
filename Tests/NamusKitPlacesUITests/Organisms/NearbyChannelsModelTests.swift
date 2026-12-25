import Foundation
import NamusKitCore
import NamusKitPlaces
import NamusKitTesting
import NamusKitUI
import Testing
@testable import NamusKitPlacesUI

@MainActor
@Suite("Nearby channels", .timeLimit(.minutes(1)))
struct NearbyChannelsModelTests {
    let world = World()

    func started(radius: Distance = .kilometers(1), refreshInterval: Duration? = .seconds(300)) async
        -> NearbyChannelsModel {
        world.report(Spot.home)
        let model = world.channels(radius: radius, refreshInterval: refreshInterval)
        await model.start()
        return model
    }

    @Test("Starting gives the person's cell and the eight around it, of the length for the radius")
    func start() async {
        let model = await started()
        #expect(model.channels.count == 9)
        #expect(model.currentChannel?.geohash == Geohash(Spot.home, length: 5))
        #expect(model.channels.first?.isCurrent == true)
        #expect(model.permission == .authorized)
        #expect(model.locationError == nil)
        #expect(world.logged(.info, "places-ui.channels", "at district precision"))
    }

    @Test("The location is found no more precisely than the cells need", arguments: [
        (Distance.kilometers(1), "district"),
        (.meters(300), "neighborhood"),
        (.meters(100), "exact")
    ])
    func precisionForRadius(_ radius: Distance, _ precision: String) async {
        let model = await started(radius: radius)
        let length = ChannelCover.cellLength(for: radius, atLatitude: Spot.home.latitude)
        #expect(model.currentChannel?.geohash == Geohash(Spot.home, length: length))
        #expect(world.logged(.info, "places-ui.channels", "at \(precision) precision"))
    }

    @Test("Before the person is asked, starting neither asks nor finds channels")
    func notAsked() async {
        let world = World(authorization: .notDetermined)
        let model = world.channels()
        await model.start()
        #expect(world.source.authorizationRequests.isEmpty)
        #expect(model.channels.isEmpty)
        #expect(model.permission == .notDetermined)
    }

    @Test("Asking for permission finds the channels when granted, in one search, and says why not when refused")
    func requestPermission() async {
        let world = World(authorization: .notDetermined)
        world.report(Spot.home)
        let source = HeldAnswerSource(world.source)
        let model = NearbyChannelsModel(source: source, clock: world.clock, now: world.now, log: world.log)
        await model.start()
        let asking = Task { await model.requestPermission() }
        // The permission the model follows takes the grant before the ask has its answer, and leaves the channels to
        // the ask.
        let followed = "Location permission changed to whileInUse"
        #expect(await eventually { world.logged(.notice, "places-ui.channels", followed) })
        await settle()
        source.release()
        await asking.value
        #expect(model.channels.count == 9)
        #expect(world.channelSearches == 1)

        let refusing = World(authorization: .notDetermined, answer: LocationAuthorization(access: .restricted))
        let refused = refusing.channels()
        await refused.requestPermission()
        #expect(refused.locationError == .notAuthorized(.restricted))
        #expect(refused.permission == .restricted)
    }

    @Test("A grant the person asked for finds the channels once, by the time the asking returns")
    func requestPermissionFindsOnce() async {
        let world = World(authorization: .notDetermined)
        let model = world.channels()
        await model.start()
        let asking = Task { await model.requestPermission() }
        // The permission's own updates report the grant while the asking still looks for a location.
        #expect(await eventually { world.logged(.notice, "places-ui.channels", "Location permission changed") })
        world.report(Spot.home)
        await asking.value
        #expect(model.channels.count == 9)
        #expect(!world.logged(.debug, "places-ui.channels", "Dropped a location found for an earlier request"))
    }

    @Test("A permission that changes while the channels are being found leaves them to the search under way")
    func permissionChangesWhileFinding() async {
        let model = world.channels()
        let starting = Task { await model.start() }
        await world.source.waitForLocationWatchers(count: 1)
        world.source.setAuthorization(LocationAuthorization(access: .granted(.always)))
        let changed = "Location permission changed to always"
        #expect(await eventually { world.logged(.notice, "places-ui.channels", changed) })
        await settle()
        world.report(Spot.home)
        await starting.value
        #expect(model.channels.count == 9)
        #expect(world.channelSearches == 1)
        #expect(world.logged(.debug, "places-ui.channels", "Left finding the channels to the ask or search under way"))
    }

    @Test("Taking the permission away takes the channels away")
    func permissionTakenAway() async {
        let model = await started()
        world.source.setAuthorization(LocationAuthorization(access: .servicesOff))
        #expect(await eventually { model.channels.isEmpty })
        #expect(model.locationError == .notAuthorized(.servicesOff))
        #expect(model.permission == .restricted)
    }

    @Test("The channels follow the person every refresh interval")
    func refreshes() async {
        let model = await started()
        world.source.report(location(Spot.farAway, at: world.clock.date.addingTimeInterval(300)))
        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .seconds(300))
        #expect(await eventually { model.currentChannel?.geohash == Geohash(Spot.farAway, length: 5) })
    }

    @Test("Without a refresh interval, nothing waits on the clock")
    func noRefreshes() async {
        _ = await started(refreshInterval: nil)
        await settle()
        #expect(world.clock.sleeperCount == 0)
    }

    @Test("A new radius finds the channels again; one that isn't a distance is refused")
    func radius() async {
        let model = await started()
        model.setRadius(.meters(.nan))
        model.setRadius(.zero)
        #expect(model.radius == .kilometers(1))
        #expect(world.logged(.warning, "places-ui.channels", "Didn't change the radius"))
        model.setRadius(.meters(300))
        #expect(model.radius == .meters(300))
        #expect(await eventually { model.currentChannel?.geohash == Geohash(Spot.home, length: 6) })
    }

    @Test("No location in time shows as unavailable")
    func timeout() async {
        let model = world.channels(refreshInterval: nil)
        let started = Task { await model.start() }
        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .seconds(15))
        await started.value
        #expect(model.locationError == .locationUnavailable)
        #expect(model.channels.isEmpty)
    }

    @Test("Stopping ends the refreshes; the channels stay")
    func stop() async {
        let model = await started()
        await world.clock.waitForSleepers(count: 1)
        model.stop()
        #expect(await eventually { world.clock.sleeperCount == 0 })
        #expect(model.channels.count == 9)
    }
}

extension World {
    /// How many times a nearby channels model set out to find the channels.
    fileprivate var channelSearches: Int {
        entries("places-ui.channels").count { $0.message.hasPrefix("Finding the channels") }
    }
}

/// A scripted source whose answer to a permission request waits, once the permission has changed and gone to its
/// streams, until the test lets it go: what follows the permission has the answer before the one who asked, as it
/// can with the system's.
private final class HeldAnswerSource: LocationSource {
    private let source: ScriptedLocationSource
    private let released = AsyncStream.makeStream(of: Void.self)

    init(_ source: ScriptedLocationSource) {
        self.source = source
    }

    /// Lets the answer go to the one who asked.
    func release() {
        released.continuation.finish()
    }

    var authorization: LocationAuthorization {
        get async { await source.authorization }
    }

    func requestAuthorization(_ scope: LocationAuthorization.Scope) async -> LocationAuthorization {
        let answer = await source.requestAuthorization(scope)
        for await _ in released.stream {}
        return answer
    }

    func authorizationUpdates() -> AsyncStream<LocationAuthorization> {
        source.authorizationUpdates()
    }

    func locationUpdates() -> AsyncStream<LocationUpdate> {
        source.locationUpdates()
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
