import Foundation
import NamusKitTesting
import Testing
@testable import NamusKitPlaces

// What the system's source logs as it asks, follows and watches, driven over a scripted Core Location.

extension LogCoverageTests {
    @Test func theSystemSourceLogsAskingFollowingAndWatching() async {
        let system = FakeLocationSystem(authorization: SystemLocationSourceTests.whileInUse)
        let source = SystemLocationSource(system: system, monitorName: "test-monitor", log: log)
        var changes = source.authorizationUpdates().makeAsyncIterator()
        _ = await changes.next()
        _ = await source.requestAuthorization(.always)
        system.change(to: SystemLocationSourceTests.always)
        // Logged before it's passed on.
        _ = await changes.next()

        var updates = source.locationUpdates().makeAsyncIterator()
        #expect(await eventually { system.state.withLock { $0.isFollowing } })
        system.yield(LiveUpdate(location: location(Places.square, at: testStartDate), diagnostics: []))
        _ = await updates.next()
        system.endLiveUpdates()
        // The stream ends after the source has logged why.
        _ = await updates.next()

        await source.startMonitoring(Region(center: Places.square, radius: .meters(150)), identifier: "home")
        await source.stopMonitoring("home")
        system.keep(["elsewhere": nil])
        _ = await source.monitoredRegions

        let category = "places.system"
        expectEntry(.info, category, "Asking for location permission always")
        expectEntry(.notice, category, "Location permission changed to always")
        expectEntry(.info, category, "Following the location: general, in the background: false")
        expectEntry(.warning, category, "The system stopped giving locations after 1")
        expectEntry(.info, category, "The system is watching \(token("home"))")
        expectEntry(.info, category, "The system stopped watching \(token("home"))")
        expectEntry(.warning, category, "Left out \(token("elsewhere")): the system doesn't watch it as a circle")
        expectEntry(.debug, category, "The system is watching 0 regions for this source")
        expectNothingPersonal()
    }
}
