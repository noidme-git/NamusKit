import Foundation
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitPlaces

@Suite("Geofences across launches, and who owns them", .timeLimit(.minutes(1)))
struct GeofenceRelaunchTests {
    let clock = ManualClock(startDate: testStartDate)
    let source = ScriptedLocationSource(authorization: LocationAuthorization(access: .granted(.always)))
    let store = InMemoryKeyValueStore()
    let home = Geofence(id: "home", region: Region(center: Places.square, radius: .meters(150)))
    let school = Geofence(id: "school", region: Region(center: Places.square.moved(north: 2_000), radius: .meters(200)))

    func makeMonitor() -> GeofenceMonitor {
        GeofenceMonitor(source: source, store: store, clock: clock)
    }

    /// The date `seconds` after the clock's start.
    func date(_ seconds: Double) -> Date {
        testStartDate.addingTimeInterval(seconds)
    }

    /// The sides the monitors keep in the store, by geofence.
    func storedSides() throws -> [String: RegionState] {
        let saved = try #require(store.load("places.geofence-sides"))
        return try JSONDecoder().decode([String: RegionState].self, from: saved)
    }

    /// Reports `state` for `id` at the clock's present date, then lets the debounce run out and be confirmed.
    func report(_ state: RegionState, for id: String, to monitor: GeofenceMonitor) async {
        source.report(state, for: id, at: clock.date)
        await source.waitUntilHandled()
        await clock.waitForSleepers(count: 1)
        clock.advance(by: monitor.debounce)
        await monitor.waitForDebounces()
    }

    @Test("At a relaunch, the crossing that woke the app is heard and counts at once, and the region isn't restarted")
    func crossingThatWokeTheApp() async throws {
        // The app was last told the device was outside; the system woke it for the device going in.
        store.save(try JSONEncoder().encode(["home": RegionState.outside]), to: "places.geofence-sides")
        let kept = MonitoredRegion(region: home.region, state: .outside, date: date(-3_600))
        let woke = RegionUpdate(identifier: "home", state: .inside, date: date(-5))
        let source = ScriptedLocationSource(monitored: ["home": kept], reportsAtLaunch: [woke])
        let monitor = GeofenceMonitor(source: source, store: store, clock: clock)
        try await monitor.replaceAll(with: [home])

        var events = monitor.events.makeAsyncIterator()
        #expect(await events.next() == GeofenceMonitor.Event(geofenceID: "home", crossing: .entered, date: date(-5)))
        #expect(await monitor.state(of: "home") == .inside)
        #expect(clock.sleeperCount == 0)
        // Taken back, not watched anew: the system still has the side it reported.
        #expect(await source.monitoredRegions["home"]?.state == .inside)
        // And the next crossing is the next event: the report that woke the app was told once.
        source.report(.outside, for: "home", at: date(0))
        await source.waitUntilHandled()
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(30))
        #expect(await events.next()?.crossing == .exited)
    }

    @Test("A crossing the system recorded while the app wasn't running is told once, from the side told before")
    func crossingRecordedWhileAway() async throws {
        do {
            let firstLaunch = GeofenceMonitor(source: source, store: store, clock: clock)
            try await firstLaunch.add(home, assuming: .inside)
            await report(.outside, for: "home", to: firstLaunch)
            var events = firstLaunch.events.makeAsyncIterator()
            #expect(await events.next()?.crossing == .exited)
        }
        await source.waitForRegionWatchers(count: 0)

        // The app isn't running; the system records the device going back inside.
        source.report(.inside, for: "home", at: date(600))
        do {
            let relaunched = GeofenceMonitor(source: source, store: store, clock: clock)
            try await relaunched.replaceAll(with: [home])
            var events = relaunched.events.makeAsyncIterator()
            #expect(await events.next() == GeofenceMonitor.Event(
                geofenceID: "home",
                crossing: .entered,
                date: date(600)
            ))
        }
        await source.waitForRegionWatchers(count: 0)

        // Another launch with nothing new tells nothing: the next event is the next crossing.
        let again = GeofenceMonitor(source: source, store: store, clock: clock)
        try await again.replaceAll(with: [home])
        #expect(await again.state(of: "home") == .inside)
        source.report(.outside, for: "home", at: clock.date)
        var events = again.events.makeAsyncIterator()
        #expect(await events.next()?.crossing == .exited)
    }

    @Test("A first side still being learned is kept at once, so a crossing from it made while away is told")
    func firstSideKeptBeforeItLasts() async throws {
        do {
            let firstLaunch = makeMonitor()
            try await firstLaunch.add(home)
            source.report(.outside, for: "home", at: date(0))
            await source.waitUntilHandled()
            #expect(await firstLaunch.state(of: "home") == .unknown)
        }
        #expect(try storedSides() == ["home": .outside])

        // The app is gone before the debounce; the system records the device going in, and wakes the app for it.
        let kept = MonitoredRegion(region: home.region, state: .inside, date: date(600))
        let woke = RegionUpdate(identifier: "home", state: .inside, date: date(600))
        let system = ScriptedLocationSource(monitored: ["home": kept], reportsAtLaunch: [woke])
        let relaunched = GeofenceMonitor(source: system, store: store, clock: clock)
        try await relaunched.replaceAll(with: [home])
        var events = relaunched.events.makeAsyncIterator()
        #expect(await events.next() == GeofenceMonitor.Event(geofenceID: "home", crossing: .entered, date: date(600)))
    }

    @Test("A side the app said to assume is kept at once, so the crossing it asked to hear is told after a relaunch")
    func assumedSideKept() async throws {
        do {
            let firstLaunch = makeMonitor()
            try await firstLaunch.add(home, assuming: .outside)
        }
        #expect(try storedSides() == ["home": .outside])

        let kept = MonitoredRegion(region: home.region, state: .inside, date: date(600))
        let system = ScriptedLocationSource(monitored: ["home": kept])
        let relaunched = GeofenceMonitor(source: system, store: store, clock: clock)
        try await relaunched.replaceAll(with: [home])
        var events = relaunched.events.makeAsyncIterator()
        #expect(await events.next() == GeofenceMonitor.Event(geofenceID: "home", crossing: .entered, date: date(600)))
    }

    @Test("After the first crossing from a side taken back, crossings wait for the debounce again")
    func debounceAfterTakingBack() async throws {
        let source = ScriptedLocationSource(monitored: ["home": MonitoredRegion(region: home.region, state: .outside)])
        let monitor = GeofenceMonitor(source: source, store: store, clock: clock)
        try await monitor.replaceAll(with: [home])
        source.report(.inside, for: "home", at: clock.date)
        var events = monitor.events.makeAsyncIterator()
        #expect(await events.next()?.crossing == .entered)

        source.report(.outside, for: "home", at: clock.date)
        await source.waitUntilHandled()
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(30))
        #expect(await events.next() == GeofenceMonitor.Event(geofenceID: "home", crossing: .exited, date: date(0)))
    }

    @Test("Adding a geofence the system still watches takes it back with the system's side")
    func addingTakesBack() async throws {
        let source = ScriptedLocationSource(monitored: ["home": MonitoredRegion(region: home.region, state: .outside)])
        let monitor = GeofenceMonitor(source: source, store: store, clock: clock)
        try await monitor.add(home, assuming: .inside)
        #expect(await monitor.state(of: "home") == .outside)
        #expect(await source.monitoredRegions["home"]?.state == .outside)

        let moved = Geofence(id: "home", region: Region(center: Places.station, radius: .meters(300)))
        let other = ScriptedLocationSource(monitored: ["home": MonitoredRegion(region: home.region, state: .outside)])
        let fresh = GeofenceMonitor(source: other, store: InMemoryKeyValueStore(), clock: clock)
        try await fresh.add(moved, assuming: .inside)
        #expect(await fresh.state(of: "home") == .inside)
        #expect(await other.monitoredRegions["home"] == MonitoredRegion(region: moved.region))
    }

    @Test("The monitor keeps the side it counts crossings from in its store, and forgets it with the geofence")
    func sidesAreKept() async throws {
        let monitor = makeMonitor()
        try await monitor.add(home, assuming: .outside)
        #expect(try storedSides() == ["home": .outside])
        source.report(.inside, for: "home", at: clock.date)
        await source.waitUntilHandled()
        #expect(try storedSides() == ["home": .outside])
        await clock.waitForSleepers(count: 1)
        clock.advance(by: monitor.debounce)
        await monitor.waitForDebounces()
        #expect(try storedSides() == ["home": .inside])

        await monitor.remove("home")
        #expect(try storedSides().isEmpty)
    }

    @Test("Two monitors, each on a source of its own, don't touch each other's regions")
    func twoMonitors() async throws {
        let schoolSource = ScriptedLocationSource(authorization: LocationAuthorization(access: .granted(.always)))
        let homes = makeMonitor()
        let schools = GeofenceMonitor(source: schoolSource, store: store, key: "schools", clock: clock)
        try await homes.replaceAll(with: [home])
        try await schools.replaceAll(with: [school])
        try await homes.replaceAll(with: [home])
        #expect(await circles(watchedBy: source) == ["home": home.region])
        #expect(await circles(watchedBy: schoolSource) == ["school": school.region])
    }
}
