import Foundation
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitPlaces

// What a geofence monitor logs: what it watches, each report it gets and each crossing, by redacted identifier.
extension LogCoverageTests {
    @Test func aGeofenceMonitorLogsWhatItWatchesAndEachCrossingByRedactedIdentifier() async throws {
        try await driveAMonitor()

        let category = "places.geofences"
        let homeToken = token("home")
        expectEntry(.info, category, "Watching \(homeToken), assuming unknown; 1 of 2")
        expectEntry(.debug, category, "Listening to the system's region reports")
        expectEntry(.info, category, "Watching \(token("tiny")), assuming outside; 2 of 2")
        let tinyToken = token("tiny")
        expectEntry(.notice, category, "\(tinyToken) is smaller than the system watches closely: it may report late")
        expectEntry(.warning, category, "Didn't watch \(token("school")): 2 geofences are watched already")
        expectEntry(.info, category, "Replaced \(homeToken), assuming unknown; 2 of 2")
        expectEntry(.debug, category, "The device may be inside \(homeToken): waiting 30.0 seconds")
        expectEntry(.debug, category, "Learned the device is inside \(homeToken)")
        expectEntry(.debug, category, "The device is still inside \(homeToken)")
        expectEntry(.debug, category, "Dropped a crossing of \(homeToken) that didn't last")
        expectEntry(.debug, category, "The system can't tell which side of \(homeToken) the device is on")
        expectEntry(.debug, category, "Dropped a report for \(token("elsewhere")), which this monitor doesn't watch")
        expectEntry(.debug, category, "The device is still outside \(homeToken), waiting to confirm")
        expectEntry(.info, category, "The device exited \(homeToken)")
        expectEntry(.info, category, "Stopped watching \(token("tiny")); 1 left")
        expectEntry(
            .debug,
            category,
            "Asked the system to stop watching \(token("nowhere")), which this monitor didn't watch"
        )
        expectEntry(.warning, category, "Didn't replace the geofences: 3 is more than 2")
        expectEntry(.info, category, "Replaced the geofences: 1 watched anew, 2 stopped, 1 in all")
        expectEntry(.debug, category, "Stopped listening to the system: no geofence is left")
        expectEntry(.info, category, "Replaced the geofences: 0 watched anew, 1 stopped, 0 in all")
        expectNothingPersonal()
    }

    /// Makes a monitor of two geofences at most, adds, replaces and refuses geofences, reports every kind of side for
    /// them and for a region it doesn't watch, lets a crossing last, and removes and replaces them all.
    func driveAMonitor() async throws {
        let clock = ManualClock(startDate: testStartDate)
        let source = ScriptedLocationSource(authorization: LocationAuthorization(access: .granted(.always)))
        let monitor = GeofenceMonitor(source: source, limit: 2, clock: clock, log: log)
        let home = Geofence(id: "home", region: Region(center: Places.square, radius: .meters(150)))
        let tiny = Geofence(id: "tiny", region: Region(center: Places.station, radius: .meters(40)))
        let school = Geofence(id: "school", region: Region(center: Places.station, radius: .meters(300)))

        try await monitor.add(home)
        try await monitor.add(tiny, assuming: .outside)
        await #expect(throws: PlacesError.tooManyGeofences(limit: 2)) { try await monitor.add(school) }
        try await monitor.add(home)

        func report(_ state: RegionState, _ id: String) async {
            source.report(state, for: id, at: clock.date)
            await source.waitUntilHandled()
        }
        await report(.inside, "home")
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(30))
        await monitor.waitForDebounces()
        await report(.inside, "home")
        await report(.outside, "home")
        await report(.inside, "home")
        await report(.unknown, "home")
        await source.startMonitoring(school.region, identifier: "elsewhere")
        await report(.inside, "elsewhere")
        await report(.outside, "home")
        await report(.outside, "home")
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(30))
        await monitor.waitForDebounces()

        await monitor.remove("tiny")
        await monitor.remove("nowhere")
        await #expect(throws: PlacesError.tooManyGeofences(limit: 2)) {
            try await monitor.replaceAll(with: [home, school, tiny])
        }
        try await monitor.replaceAll(with: [school])
        try await monitor.replaceAll(with: [])
    }
}
