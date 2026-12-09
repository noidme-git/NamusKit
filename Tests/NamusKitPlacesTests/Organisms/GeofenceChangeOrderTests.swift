import Foundation
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitPlaces

/// Calls made while another waits on the system: each runs after the ones asked for before it, so none undoes another
/// and the monitor keeps listening while it watches a geofence.
@Suite("Geofence changes, one at a time", .timeLimit(.minutes(1)))
struct GeofenceChangeOrderTests {
    let clock = ManualClock(startDate: testStartDate)
    let logs = AwaitedLogSink()
    let home = Geofence(id: "home", region: Region(center: Places.square, radius: .meters(150)))
    let school = Geofence(id: "school", region: Region(center: Places.square.moved(north: 2_000), radius: .meters(200)))

    /// A monitor over `source` that counts a crossing at once, so a test hears it without moving the clock.
    func makeMonitor(_ source: HeldRegionsSource, limit: Int = 20) -> GeofenceMonitor {
        let log = Log(category: "test", sink: logs, minimumLevel: .debug)
        return GeofenceMonitor(
            source: source,
            store: InMemoryKeyValueStore(),
            debounce: .zero,
            limit: limit,
            clock: clock,
            log: log
        )
    }

    /// Holds the monitor's next read of the regions, starts `first`, which makes that read, and, once it's held,
    /// starts `second`; lets the read go once `second` waits its turn, and returns both tasks.
    func interleave<First: Sendable, Second: Sendable>(
        on source: HeldRegionsSource,
        _ first: @escaping @Sendable () async throws -> First,
        _ second: @escaping @Sendable () async throws -> Second
    ) async -> (Task<First, any Error>, Task<Second, any Error>) {
        source.holdNextRead()
        let firstTask = Task { try await first() }
        await source.waitUntilHeld()
        let secondTask = Task { try await second() }
        await logs.waitForEntry(containing: "Waiting for an earlier change to the geofences to finish")
        source.release()
        return (firstTask, secondTask)
    }

    @Test("Removing a geofence while another is being added leaves the monitor listening for the added one")
    func removeWhileAdding() async throws {
        let source = HeldRegionsSource(ScriptedLocationSource())
        let monitor = makeMonitor(source)
        try await monitor.add(school, assuming: .outside)

        let (adding, removing) = await interleave(on: source) {
            try await monitor.add(home, assuming: .outside)
        } _: {
            await monitor.remove("school")
        }
        try await adding.value
        try await removing.value

        #expect(await monitor.geofences == [home])
        #expect(source.base.regionWatcherCount == 1)
        source.base.report(.inside, for: "home", at: clock.date)
        var events = monitor.events.makeAsyncIterator()
        #expect(await events.next() == GeofenceMonitor.Event(geofenceID: "home", crossing: .entered, date: clock.date))
    }

    @Test("At a launch, removing a region while the geofences are taken back leaves the monitor listening")
    func removeWhileReplacingAtLaunch() async throws {
        let kept = MonitoredRegion(region: home.region, state: .outside, date: testStartDate.addingTimeInterval(-60))
        let source = HeldRegionsSource(ScriptedLocationSource(monitored: ["home": kept]))
        let monitor = makeMonitor(source)

        let (replacing, removing) = await interleave(on: source) {
            try await monitor.replaceAll(with: [home])
        } _: {
            await monitor.remove("elsewhere")
        }
        try await replacing.value
        try await removing.value

        #expect(await monitor.geofences == [home])
        #expect(source.base.regionWatcherCount == 1)
        source.base.report(.inside, for: "home", at: clock.date)
        var events = monitor.events.makeAsyncIterator()
        #expect(await events.next() == GeofenceMonitor.Event(geofenceID: "home", crossing: .entered, date: clock.date))
    }

    @Test("A geofence added while all are being replaced is added after, so the replacement doesn't undo it")
    func addWhileReplacing() async throws {
        let source = HeldRegionsSource(ScriptedLocationSource())
        let monitor = makeMonitor(source)

        let (replacing, adding) = await interleave(on: source) {
            try await monitor.replaceAll(with: [home])
        } _: {
            try await monitor.add(school)
        }
        try await replacing.value
        try await adding.value

        #expect(await monitor.geofences == [home, school])
        #expect(await circles(watchedBy: source.base) == ["home": home.region, "school": school.region])
    }

    @Test("A geofence added while all are being replaced is refused when the replacement fills the limit")
    func addWhileReplacingAtTheLimit() async throws {
        let source = HeldRegionsSource(ScriptedLocationSource())
        let monitor = makeMonitor(source, limit: 1)

        let (replacing, adding) = await interleave(on: source) {
            try await monitor.replaceAll(with: [home])
        } _: {
            try await monitor.add(school)
        }
        try await replacing.value
        await #expect(throws: PlacesError.tooManyGeofences(limit: 1)) { try await adding.value }

        #expect(await monitor.geofences == [home])
        #expect(await circles(watchedBy: source.base) == ["home": home.region])
    }
}
