import CoreLocation
import Foundation
import NamusKitTesting
import Testing
@testable import NamusKitPlaces

@Suite("The system's location source, over a scripted Core Location", .timeLimit(.minutes(1)))
struct SystemLocationSourceTests {
    static let notDetermined = SystemAuthorization(status: .notDetermined, accuracy: .fullAccuracy)
    // While in use, which macOS doesn't name but iOS reports: Core Location's raw value 4.
    static let whileInUse = SystemAuthorization(status: CLAuthorizationStatus(rawValue: 4)!, accuracy: .fullAccuracy)
    static let always = SystemAuthorization(status: .authorizedAlways, accuracy: .fullAccuracy)
    static let denied = SystemAuthorization(status: .denied, accuracy: .fullAccuracy)

    let home = Region(center: Places.square, radius: .meters(150))

    func source(
        over system: FakeLocationSystem,
        activity: SystemLocationSource.Activity = .general
    ) -> SystemLocationSource {
        SystemLocationSource(system: system, monitorName: "test-monitor", activity: activity)
    }

    // MARK: Permission

    @Test("Asking before the person has answered shows the prompt and waits for their answer")
    func asksAndWaits() async {
        let system = FakeLocationSystem(authorization: Self.notDetermined)
        let source = source(over: system)
        async let answer = source.requestAuthorization(.whileInUse)
        #expect(await eventually { system.state.withLock { $0.requests == [.whileInUse] } })

        system.change(to: Self.denied)
        #expect(await answer == LocationAuthorization(access: .denied))
    }

    @Test("An answer the person gives at once is the one returned, not the permission before it")
    func returnsTheAnswer() async {
        let system = FakeLocationSystem(authorization: Self.notDetermined, answer: Self.whileInUse)
        #expect(await source(over: system).requestAuthorization(.whileInUse) == LocationAuthorization(
            access: .granted(.whileInUse)
        ))
        #expect(system.requests == [.whileInUse])
    }

    @Test("Asking for always while in use shows the prompt once and returns at once; the answer comes as a change")
    func asksForAlwaysOnce() async {
        let system = FakeLocationSystem(authorization: Self.whileInUse)
        let source = source(over: system)
        let inUse = LocationAuthorization(access: .granted(.whileInUse))
        var changes = source.authorizationUpdates().makeAsyncIterator()
        #expect(await changes.next() == inUse, "the present permission comes first")

        #expect(await source.requestAuthorization(.always) == inUse)
        #expect(await source.requestAuthorization(.always) == inUse)
        #expect(system.requests == [.always], "the system shows the prompt for always only once")

        system.change(to: Self.always)
        #expect(await changes.next() == LocationAuthorization(access: .granted(.always)))
    }

    @Test("When the system can't ask, the present permission comes back without a prompt")
    func cannotAsk() async {
        let denied = FakeLocationSystem(authorization: Self.denied)
        #expect(await source(over: denied).requestAuthorization(.whileInUse) == LocationAuthorization(access: .denied))
        let servicesOff = FakeLocationSystem(authorization: Self.denied, servicesEnabled: false)
        #expect(await source(over: servicesOff).requestAuthorization(.always) == LocationAuthorization(
            access: .servicesOff
        ))
        #expect(denied.requests.isEmpty && servicesOff.requests.isEmpty)
    }

    // MARK: Location

    @Test("Following passes on locations, says once when none comes, and reports later permission changes only")
    func follows() async {
        let system = FakeLocationSystem(authorization: Self.whileInUse)
        let source = source(over: system, activity: .fitness)
        var updates = source.locationUpdates().makeAsyncIterator()
        #expect(await eventually { system.state.withLock { $0.isFollowing && !$0.managers.isEmpty } })
        #expect(system.state.withLock({ $0.configurations }) == ["fitness"])

        let here = location(Places.square, at: testStartDate)
        let later = location(Places.station, at: testStartDate.addingTimeInterval(60))
        system.yield(LiveUpdate(location: here, diagnostics: []))
        #expect(await updates.next() == .location(here))
        system.yield(LiveUpdate(location: nil, diagnostics: [.locationUnavailable]))
        #expect(await updates.next() == .unavailable)
        system.yield(LiveUpdate(location: nil, diagnostics: [.locationUnavailable]))
        system.yield(LiveUpdate(location: later, diagnostics: []))
        #expect(await updates.next() == .location(later), "still unavailable is said once")

        system.change(to: Self.always)
        #expect(await updates.next() == .authorizationChanged(LocationAuthorization(access: .granted(.always))))
    }

    @Test("When the system stops giving locations for good, the stream ends")
    func endsWithTheSystem() async {
        let system = FakeLocationSystem(authorization: Self.whileInUse)
        var updates = source(over: system).locationUpdates().makeAsyncIterator()
        #expect(await eventually { system.state.withLock { $0.isFollowing } })

        system.endLiveUpdates()
        #expect(await updates.next() == nil)
    }

    @Test("A reader that stops stops the system's updates")
    func stopsWithTheReader() async {
        let system = FakeLocationSystem(authorization: Self.whileInUse)
        let source = source(over: system)
        let reading = Task {
            for await _ in source.locationUpdates() {}
        }
        #expect(await eventually { system.state.withLock { $0.isFollowing } })

        reading.cancel()
        #expect(await eventually { system.state.withLock { !$0.isFollowing } })
    }

    // MARK: Regions

    @Test("One monitor is made however many ask at once, and its events reach every region stream")
    func oneMonitor() async {
        let system = FakeLocationSystem(authorization: Self.always)
        let source = source(over: system)
        var first = source.regionUpdates().makeAsyncIterator()
        var second = source.regionUpdates().makeAsyncIterator()
        async let adding: Void = source.startMonitoring(home, identifier: "home")
        async let removing: Void = source.stopMonitoring("old")
        _ = await (adding, removing)
        #expect(system.state.withLock({ $0.monitorNames }) == ["test-monitor"])
        #expect(system.state.withLock({ $0.added }) == ["home": home])
        #expect(system.state.withLock({ $0.removed }) == ["old"])

        #expect(await eventually { system.state.withLock { $0.events != nil } })
        let update = RegionUpdate(identifier: "home", state: .inside, date: testStartDate)
        system.report(RegionEvent(update: update, diagnostics: []))
        #expect(await first.next() == update)
        #expect(await second.next() == update)
    }

    @Test("The regions the monitor keeps come back with their sides; one that isn't a circle is left out")
    func keptRegions() async {
        let system = FakeLocationSystem(authorization: Self.always)
        let kept = MonitoredRegion(region: home, state: .inside, date: testStartDate)
        system.keep(["home": kept, "not-a-circle": nil])
        #expect(await source(over: system).monitoredRegions == ["home": kept])
    }
}
