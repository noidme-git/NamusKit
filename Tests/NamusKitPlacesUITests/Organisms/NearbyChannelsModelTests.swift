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

    @Test("Asking for permission finds the channels when granted, and says why not when refused")
    func requestPermission() async {
        let world = World(authorization: .notDetermined)
        world.report(Spot.home)
        let model = world.channels()
        await model.start()
        await model.requestPermission()
        // The grant reaches the model twice, from the answer and from the permission it follows: the second search
        // can overtake the first, whose location is then dropped, and find the channels after the ask returns.
        #expect(await eventually { model.channels.count == 9 })

        let refusing = World(authorization: .notDetermined, answer: LocationAuthorization(access: .restricted))
        let refused = refusing.channels()
        await refused.requestPermission()
        #expect(refused.locationError == .notAuthorized(.restricted))
        #expect(refused.permission == .restricted)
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
