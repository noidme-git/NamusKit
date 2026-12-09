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
        expectEntry(.debug, category, "Kept a report for \(token("elsewhere")), which this monitor doesn't watch yet")
        expectEntry(.debug, category, "The device is still outside \(homeToken), waiting to confirm")
        expectEntry(.info, category, "The device exited \(homeToken)")
        expectEntry(.info, category, "Stopped watching \(token("tiny")); 1 left")
        expectEntry(.debug, category, "Kept outside as the side of \(tinyToken)")
        expectEntry(.debug, category, "Kept inside as the side of \(homeToken)")
        expectEntry(.debug, category, "Forgot the side kept for \(tinyToken)")
        expectEntry(
            .debug,
            category,
            "Asked the system to stop watching \(token("nowhere")), which this monitor didn't watch"
        )
        expectEntry(.warning, category, "Didn't replace the geofences: 3 is more than 2")
        expectEntry(.info, category, "Replaced the geofences: 1 anew, 0 taken back, 2 stopped, 1 in all")
        expectEntry(.debug, category, "Stopped listening to the system: no geofence is left")
        expectEntry(.info, category, "Replaced the geofences: 0 anew, 0 taken back, 1 stopped, 0 in all")
        expectNothingPersonal()
    }

    /// Makes a monitor of two geofences at most, adds, replaces and refuses geofences, reports every kind of side for
    /// them and for a region it doesn't watch, lets a crossing last, and removes and replaces them all.
    func driveAMonitor() async throws {
        let clock = ManualClock(startDate: testStartDate)
        let source = ScriptedLocationSource(authorization: LocationAuthorization(access: .granted(.always)))
        let monitor = GeofenceMonitor(source: source, store: InMemoryKeyValueStore(), limit: 2, clock: clock, log: log)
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

    @Test func aGeofenceMonitorLogsWhatItTakesBackAfterARelaunch() async throws {
        let category = "places.geofences"
        let clock = ManualClock(startDate: testStartDate)
        let home = Geofence(id: "home", region: Region(center: Places.square, radius: .meters(150)))
        let school = Geofence(id: "school", region: Region(center: Places.station, radius: .meters(300)))

        let broken = InMemoryKeyValueStore(["places.geofence-sides": Data("[1, 2".utf8)])
        _ = GeofenceMonitor(source: ScriptedLocationSource(), store: broken, clock: clock, log: log)
        expectEntry(
            .warning,
            category,
            "Couldn't read the sides of the geofences kept before, so starting without them"
        )

        let told = try JSONEncoder().encode(["home": RegionState.outside])
        let store = InMemoryKeyValueStore(["places.geofence-sides": told])
        let source = ScriptedLocationSource(
            authorization: LocationAuthorization(access: .granted(.always)),
            monitored: [
                "home": MonitoredRegion(region: home.region, state: .inside, date: testStartDate),
                "school": MonitoredRegion(region: school.region)
            ]
        )
        let monitor = GeofenceMonitor(source: source, store: store, clock: clock, log: log)
        try await monitor.add(home)
        source.report(.inside, for: "school", at: clock.date)
        await source.waitUntilHandled()
        try await monitor.add(school)

        let homeToken = token("home")
        let schoolToken = token("school")
        expectEntry(.debug, category, "Read the sides kept for the geofences: 1")
        expectEntry(.info, category, "Took back \(homeToken), inside when the system last said; 1 of 20")
        expectEntry(.info, category, "The device crossed \(homeToken) while the app wasn't running")
        expectEntry(.debug, category, "Counted a crossing of \(homeToken) at once: the system kept watching it")
        expectEntry(.info, category, "The device entered \(homeToken)")
        expectEntry(.debug, category, "Kept a report for \(schoolToken), which this monitor doesn't watch yet")
        expectEntry(.info, category, "Took back \(schoolToken), inside when the system last said; 2 of 20")
        expectEntry(.debug, category, "Passing on a report for \(schoolToken) that came before it was taken back")
        expectNothingPersonal()
    }

    @Test func aGeofenceMonitorLogsAChangeThatWaitsForAnEarlierOne() async throws {
        let awaited = AwaitedLogSink()
        let both = Log(
            category: "app",
            sink: FanOutLogSink([sink, awaited]),
            minimumLevel: .debug,
            redactor: redactor,
            now: { .distantPast }
        )
        let source = HeldRegionsSource(ScriptedLocationSource())
        let clock = ManualClock(startDate: testStartDate)
        let monitor = GeofenceMonitor(source: source, store: InMemoryKeyValueStore(), clock: clock, log: both)
        let home = Geofence(id: "home", region: Region(center: Places.square, radius: .meters(150)))

        source.holdNextRead()
        let adding = Task { try await monitor.add(home) }
        await source.waitUntilHeld()
        let removing = Task { await monitor.remove("home") }
        await awaited.waitForEntry(containing: "Waiting for an earlier change")
        source.release()
        try await adding.value
        await removing.value

        expectEntry(.debug, "places.geofences", "Waiting for an earlier change to the geofences to finish")
        expectEntry(.info, "places.geofences", "Stopped watching \(token("home")); 0 left")
        expectNothingPersonal()
    }

    @Test func theSystemSourceLogsWhatTheSystemSaysAboutItsUpdatesAndRegions() {
        var system = log
        system.category = "places.system"
        SystemLocationSource.note([.insufficientlyInUse, .stationary, .accuracyLimited], after: [], in: system)
        SystemLocationSource.note([.stationary, .locationUnavailable], after: [
            .insufficientlyInUse, .stationary, .accuracyLimited
        ], in: system)
        MonitorHolder.note(
            [.conditionLimitExceeded, .accuracyLimited, .authorizationRequestInProgress],
            for: "home",
            in: system
        )

        let category = "places.system"
        expectEntry(
            .warning,
            category,
            "Location updates: insufficientlyInUse, the app isn't in use and has no background session"
        )
        expectEntry(.notice, category, "Location updates: accuracyLimited, Precise Location is off")
        expectEntry(.debug, category, "Location updates: stationary, the device is still")
        expectEntry(
            .debug,
            category,
            "Location updates: locationUnavailable, the device can't tell where it is for now"
        )
        expectEntry(.debug, category, "Location updates: insufficientlyInUse no longer")
        expectEntry(.debug, category, "Location updates: accuracyLimited no longer")
        #expect(sink.entries.filter { $0.message.contains("stationary") }.count == 1)
        let homeToken = token("home")
        expectEntry(
            .error,
            category,
            "Watching \(homeToken): conditionLimitExceeded, the app watches more regions than allowed"
        )
        expectEntry(.warning, category, "Watching \(homeToken): accuracyLimited, Precise Location is off")
        expectEntry(
            .debug,
            category,
            "Watching \(homeToken): authorizationRequestInProgress, the person is being asked"
        )
        expectNothingPersonal()
    }
}
