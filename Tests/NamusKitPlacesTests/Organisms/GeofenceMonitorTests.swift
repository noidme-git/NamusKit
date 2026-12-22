import Foundation
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitPlaces

@Suite("Geofences", .timeLimit(.minutes(1)))
struct GeofenceMonitorTests {
    let clock = ManualClock(startDate: testStartDate)
    let source = ScriptedLocationSource(authorization: LocationAuthorization(access: .granted(.always)))
    let store = InMemoryKeyValueStore()
    let home = Geofence(id: "home", region: Region(center: Places.square, radius: .meters(150)))
    let school = Geofence(id: "school", region: Region(center: Places.square.moved(north: 2_000), radius: .meters(200)))

    func makeMonitor(debounce: Duration = .seconds(30), limit: Int = 20) -> GeofenceMonitor {
        GeofenceMonitor(source: source, store: store, debounce: debounce, limit: limit, clock: clock)
    }

    /// The date `seconds` after the clock's start.
    func date(_ seconds: Double) -> Date {
        testStartDate.addingTimeInterval(seconds)
    }

    /// Reports `state` for `id` at the clock's present date, then lets the debounce run out and be confirmed.
    func report(_ state: RegionState, for id: String, to monitor: GeofenceMonitor) async {
        source.report(state, for: id, at: clock.date)
        await source.waitUntilHandled()
        await clock.waitForSleepers(count: 1)
        clock.advance(by: monitor.debounce)
        await monitor.waitForDebounces()
    }

    // MARK: Watching

    @Test("Adding a geofence has the system watch its region, with the side not known yet")
    func adding() async throws {
        let monitor = makeMonitor()
        try await monitor.add(home)
        #expect(await circles(watchedBy: source) == ["home": home.region])
        #expect(await monitor.geofences == [home])
        #expect(await monitor.state(of: "home") == .unknown)
        #expect(source.regionWatcherCount == 1)
    }

    @Test("A monitor made without settings debounces 30 seconds and watches up to 20")
    func defaults() {
        let monitor = GeofenceMonitor(source: source, store: store)
        #expect(monitor.debounce == .seconds(30))
        #expect(monitor.limit == 20)
    }

    @Test("The first side reported is learned quietly, once it lasts")
    func firstSideIsQuiet() async throws {
        let monitor = makeMonitor()
        try await monitor.add(home)
        await report(.inside, for: "home", to: monitor)
        await report(.outside, for: "home", to: monitor)

        var events = monitor.events.makeAsyncIterator()
        #expect(await events.next() == GeofenceMonitor.Event(geofenceID: "home", crossing: .exited, date: date(30)))
        #expect(await monitor.state(of: "home") == .outside)
    }

    @Test("Assuming the device is outside, being inside is an entry, dated when it was first reported")
    func assumedOutside() async throws {
        let monitor = makeMonitor()
        try await monitor.add(home, assuming: .outside)
        clock.advance(by: .seconds(5))
        await report(.inside, for: "home", to: monitor)

        var events = monitor.events.makeAsyncIterator()
        #expect(await events.next() == GeofenceMonitor.Event(geofenceID: "home", crossing: .entered, date: date(5)))
        #expect(await monitor.state(of: "home") == .inside)
    }

    @Test("A crossing that goes back within the debounce isn't one; the next that lasts is")
    func flicker() async throws {
        let monitor = makeMonitor()
        try await monitor.add(home, assuming: .inside)
        source.report(.outside, for: "home", at: clock.date)
        await source.waitUntilHandled()
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(10))
        source.report(.inside, for: "home", at: clock.date)
        await source.waitUntilHandled()
        #expect(clock.sleeperCount == 0)
        clock.advance(by: .seconds(60))

        await report(.outside, for: "home", to: monitor)
        var events = monitor.events.makeAsyncIterator()
        #expect(await events.next() == GeofenceMonitor.Event(geofenceID: "home", crossing: .exited, date: date(70)))
    }

    @Test("The same side reported again is one crossing, dated from the first report")
    func repeatedReports() async throws {
        let monitor = makeMonitor()
        try await monitor.add(home, assuming: .outside)
        source.report(.inside, for: "home", at: clock.date)
        await source.waitUntilHandled()
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(10))
        source.report(.inside, for: "home", at: clock.date)
        await source.waitUntilHandled()
        clock.advance(by: .seconds(20))
        var events = monitor.events.makeAsyncIterator()
        #expect(await events.next() == GeofenceMonitor.Event(geofenceID: "home", crossing: .entered, date: date(0)))

        await report(.outside, for: "home", to: monitor)
        #expect(await events.next() == GeofenceMonitor.Event(geofenceID: "home", crossing: .exited, date: date(30)))
    }

    @Test("With no debounce, a crossing counts at once")
    func noDebounce() async throws {
        let monitor = makeMonitor(debounce: .zero)
        try await monitor.add(home, assuming: .outside)
        source.report(.inside, for: "home", at: clock.date)
        var events = monitor.events.makeAsyncIterator()
        #expect(await events.next() == GeofenceMonitor.Event(geofenceID: "home", crossing: .entered, date: date(0)))
        #expect(clock.sleeperCount == 0)
    }

    @Test("Unknown reports, and reports for regions the monitor doesn't watch, change nothing")
    func ignoredReports() async throws {
        let monitor = makeMonitor()
        try await monitor.add(home, assuming: .outside)
        await source.startMonitoring(school.region, identifier: "elsewhere")
        source.report(.unknown, for: "home", at: clock.date)
        source.report(.inside, for: "elsewhere", at: clock.date)
        await source.waitUntilHandled()
        #expect(clock.sleeperCount == 0)
        #expect(await monitor.state(of: "home") == .outside)
        #expect(await monitor.state(of: "elsewhere") == .unknown)
    }

    @Test("Each geofence has its own debounce and side")
    func separateGeofences() async throws {
        let monitor = makeMonitor()
        try await monitor.add(home, assuming: .inside)
        try await monitor.add(school, assuming: .outside)
        source.report(.outside, for: "home", at: clock.date)
        source.report(.inside, for: "school", at: clock.date)
        await source.waitUntilHandled()
        await clock.waitForSleepers(count: 2)
        clock.advance(by: .seconds(30))

        var events = monitor.events.makeAsyncIterator()
        let first = await events.next()
        let second = await events.next()
        #expect(Set([first, second].compactMap { $0 }) == [
            GeofenceMonitor.Event(geofenceID: "home", crossing: .exited, date: date(0)),
            GeofenceMonitor.Event(geofenceID: "school", crossing: .entered, date: date(0))
        ])
    }

    // MARK: Limits, removing and replacing

    @Test("The monitor watches up to its limit; replacing one at the limit is fine")
    func limit() async throws {
        let monitor = makeMonitor(limit: 1)
        try await monitor.add(home)
        await #expect(throws: PlacesError.tooManyGeofences(limit: 1)) { try await monitor.add(school) }
        let moved = Geofence(id: "home", region: Region(center: Places.station, radius: .meters(300)))
        try await monitor.add(moved)
        #expect(await monitor.geofences == [moved])
        #expect(await circles(watchedBy: source) == ["home": moved.region])
    }

    @Test("A limit below zero counts as zero: nothing is watched, and replacing all with none still clears")
    func negativeLimit() async throws {
        let monitor = makeMonitor(limit: -3)
        #expect(monitor.limit == 0)
        await #expect(throws: PlacesError.tooManyGeofences(limit: 0)) { try await monitor.add(home) }
        try await monitor.replaceAll(with: [])
        #expect(await monitor.geofences.isEmpty)
        #expect(await source.monitoredRegions.isEmpty)
    }

    @Test("Removing a geofence stops the system watching it and drops its pending crossing")
    func removing() async throws {
        let monitor = makeMonitor()
        try await monitor.add(home, assuming: .outside)
        source.report(.inside, for: "home", at: clock.date)
        await source.waitUntilHandled()
        await clock.waitForSleepers(count: 1)

        await monitor.remove("home")
        #expect(clock.sleeperCount == 0)
        #expect(await source.monitoredRegions.isEmpty)
        #expect(await monitor.geofences.isEmpty)
        #expect(await monitor.state(of: "home") == .unknown)
        await source.waitForRegionWatchers(count: 0)
    }

    @Test("Removing a region left from an earlier launch asks the system to stop watching it")
    func removingALeftover() async {
        let source = ScriptedLocationSource(monitored: ["old": MonitoredRegion(region: home.region)])
        let monitor = GeofenceMonitor(source: source, store: store, clock: clock)
        await monitor.remove("old")
        #expect(await source.monitoredRegions.isEmpty)
    }

    @Test("Replacing all stops leftovers and removed ones, adds new ones, and keeps unchanged ones' sides")
    func replacingAll() async throws {
        let leftover = Region(center: Places.station, radius: .meters(500))
        let source = ScriptedLocationSource(monitored: ["leftover": MonitoredRegion(region: leftover)])
        let monitor = GeofenceMonitor(source: source, store: store, clock: clock)
        let gone = Geofence(id: "gone", region: Region(center: Places.station, radius: .meters(120)))
        try await monitor.add(home, assuming: .inside)
        try await monitor.add(gone)

        try await monitor.replaceAll(with: [school, home])
        #expect(Set(await source.monitoredRegions.keys) == ["home", "school"])
        #expect(await monitor.geofences == [home, school])
        #expect(await monitor.state(of: "home") == .inside)
        #expect(await monitor.state(of: "school") == .unknown)
    }

    @Test("Replacing all with more than the limit changes nothing")
    func replacingTooMany() async throws {
        let monitor = makeMonitor(limit: 1)
        try await monitor.add(home)
        await #expect(throws: PlacesError.tooManyGeofences(limit: 1)) {
            try await monitor.replaceAll(with: [home, school])
        }
        #expect(await monitor.geofences == [home])
        #expect(await circles(watchedBy: source) == ["home": home.region])
    }

    @Test("Of two geofences with one identifier, the later one counts")
    func replacingWithDuplicates() async throws {
        let monitor = makeMonitor()
        let later = Geofence(id: "home", region: Region(center: Places.station, radius: .meters(400)))
        try await monitor.replaceAll(with: [home, later])
        #expect(await monitor.geofences == [later])
    }

    @Test("Replacing all with none stops listening to the system")
    func replacingWithNone() async throws {
        let monitor = makeMonitor()
        try await monitor.add(home)
        try await monitor.replaceAll(with: [])
        #expect(await source.monitoredRegions.isEmpty)
        await source.waitForRegionWatchers(count: 0)
    }
}
