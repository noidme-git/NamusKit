import Foundation
import NamusKitCore
import NamusKitPlaces
import NamusKitTesting
import Testing
@testable import NamusKitPlacesUI

extension LogCoverageTests {
    @Test("Channels log appearing, the precision, what they found, the radius, refreshes and going away")
    func channels() async {
        world.report(Spot.home)
        let model = world.channels()
        await model.start()
        model.setRadius(.meters(-5))
        model.setRadius(.meters(300))
        #expect(await eventually { model.currentChannel?.geohash.length == 6 })
        world.source.report(location(Spot.farAway, at: world.clock.date.addingTimeInterval(300)))
        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .seconds(300))
        #expect(await eventually { model.currentChannel?.geohash == Geohash(Spot.farAway, length: 6) })
        world.source.setAuthorization(LocationAuthorization(access: .denied))
        #expect(await eventually { model.channels.isEmpty })
        model.stop()

        let category = "places-ui.channels"
        expectEntry(.notice, category, "Nearby channels appeared, for a radius of 1000.0 m")
        expectEntry(.info, category, "Finding the channels at district precision")
        expectEntry(.info, category, "Found 9 channels of 5 characters")
        expectEntry(.warning, category, "Didn't change the radius")
        expectEntry(.notice, category, "The radius changed to 300.0 m")
        expectEntry(.debug, category, "Refreshing the channels after 300.0 seconds")
        expectEntry(.info, category, "Found 9 channels of 6 characters")
        // Whether the person moved is movement data: no entry says it.
        for entry in world.entries(category) {
            #expect(entry.message.contains("cell changed") == false, "\(entry.message)")
            #expect(entry.message.contains("same as before") == false, "\(entry.message)")
        }
        expectEntry(.notice, category, "Location permission changed to denied")
        expectEntry(.notice, category, "Forgot the channels: permission was taken away")
        expectEntry(.notice, category, "Nearby channels went away")
        expectNothingPersonal()
        expectOnlyKnownCategories()
    }

    @Test("Channels log asking, refusals and a location that didn't come")
    func channelFailures() async {
        let world = World(authorization: .notDetermined, answer: LocationAuthorization(access: .denied))
        let model = world.channels(refreshInterval: nil)
        await model.start()
        await model.requestPermission()
        #expect(world.logged(.debug, "places-ui.channels", "Not finding the channels: permission is notDetermined"))
        #expect(world.logged(.info, "places-ui.channels", "Asking for location permission"))
        #expect(world.logged(.warning, "places-ui.channels", "Didn't find the channels: PlacesUIError.notAuthorized"))

        let waiting = self.world.channels(refreshInterval: nil)
        let started = Task { await waiting.start() }
        await self.world.clock.waitForSleepers(count: 1)
        self.world.clock.advance(by: .seconds(15))
        await started.value
        expectEntry(.error, "places-ui.channels", "Couldn't find the channels: PlacesUIError.locationUnavailable")
    }
}
