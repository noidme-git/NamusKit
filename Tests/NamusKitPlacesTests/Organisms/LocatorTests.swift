import Foundation
import NamusKitTesting
import Testing
@testable import NamusKitPlaces

@Suite("Finding the location once", .timeLimit(.minutes(1)))
struct LocatorTests {
    let clock = ManualClock(startDate: testStartDate)

    func makeLocator(_ source: ScriptedLocationSource) -> Locator {
        let clock = clock
        return Locator(source: source, clock: clock, now: { clock.date })
    }

    func granted() -> ScriptedLocationSource {
        ScriptedLocationSource(authorization: LocationAuthorization(access: .granted(.whileInUse)))
    }

    @Test("A recent location is coarsened to a district's precision by default")
    func districtByDefault() async throws {
        let source = granted()
        source.report(location(Places.square, accuracy: 30, at: testStartDate))
        let found = try await makeLocator(source).currentLocation()
        #expect(found.coordinate == Geohash(Places.square, length: 5).center)
        #expect(found.coordinate != Places.square)
        await source.waitForLocationWatchers(count: 0)
    }

    @Test("Asked for exact, the locator gives the location as it is")
    func exact() async throws {
        let source = granted()
        let here = location(Places.square, accuracy: 30, at: testStartDate)
        source.report(here)
        #expect(try await makeLocator(source).currentLocation(precision: .exact) == here)
    }

    @Test("When the app hasn't asked, the locator asks for while-in-use access first")
    func asks() async throws {
        let source = ScriptedLocationSource(location: location(Places.square, at: testStartDate))
        _ = try await makeLocator(source).currentLocation()
        #expect(source.authorizationRequests == [.whileInUse])
    }

    @Test("When the person says no, the locator throws their answer")
    func personSaysNo() async throws {
        let source = ScriptedLocationSource(answer: LocationAuthorization(access: .denied))
        await #expect(throws: PlacesError.notAuthorized(.denied)) { try await makeLocator(source).currentLocation() }
        #expect(source.locationWatcherCount == 0)
    }

    @Test("Without permission, the locator throws the access without asking", arguments: [
        LocationAuthorization.Access.denied, .restricted, .servicesOff
    ])
    func withoutPermission(access: LocationAuthorization.Access) async {
        let source = ScriptedLocationSource(authorization: LocationAuthorization(access: access))
        await #expect(throws: PlacesError.notAuthorized(access)) { try await makeLocator(source).currentLocation() }
        #expect(source.authorizationRequests.isEmpty)
    }

    @Test("A location kept from long ago is left out, and the next recent one is found")
    func waitsForARecentLocation() async throws {
        let source = granted()
        source.report(location(Places.station, at: testStartDate.addingTimeInterval(-3_600)))
        let locator = makeLocator(source)
        let finding = Task { try await locator.currentLocation(precision: .exact) }
        await source.waitForLocationWatchers(count: 1)
        let recent = location(Places.square, at: testStartDate)
        source.report(recent)
        #expect(try await finding.value == recent)
    }

    @Test("When time runs out, the most accurate rough location is the answer")
    func fallsBackToTheBest() async throws {
        let source = granted()
        let locator = makeLocator(source)
        let finding = Task { try await locator.currentLocation(precision: .exact, timeout: .seconds(10)) }
        await source.waitForLocationWatchers(count: 1)
        source.report(location(Places.square, accuracy: 900, at: testStartDate))
        source.report(location(Places.square.moved(north: 20), accuracy: 400, at: testStartDate))
        source.report(location(Places.square, accuracy: 2_000, at: testStartDate))
        await source.waitUntilHandled()
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(10))

        let found = try await finding.value
        #expect(found.accuracy == .meters(400))
        #expect(found.coordinate == Places.square.moved(north: 20))
    }

    @Test("When time runs out with nothing recent, the locator throws, and stops following the location")
    func timesOut() async throws {
        let source = granted()
        let locator = makeLocator(source)
        let finding = Task { try await locator.currentLocation(timeout: .seconds(5)) }
        await source.waitForLocationWatchers(count: 1)
        source.reportUnavailable()
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))

        await #expect(throws: PlacesError.locationUnavailable) { try await finding.value }
        await source.waitForLocationWatchers(count: 0)
        #expect(clock.sleeperCount == 0)
    }

    @Test("When the system stops giving locations, the locator throws")
    func sourceEnds() async throws {
        let source = granted()
        let locator = makeLocator(source)
        let finding = Task { try await locator.currentLocation() }
        await source.waitForLocationWatchers(count: 1)
        source.finishLocationUpdates()
        await #expect(throws: PlacesError.locationUnavailable) { try await finding.value }
    }

    @Test("When the person takes permission away while it looks, the locator throws")
    func permissionTakenAway() async throws {
        let source = granted()
        let locator = makeLocator(source)
        let finding = Task { try await locator.currentLocation() }
        await source.waitForLocationWatchers(count: 1)
        source.setAuthorization(LocationAuthorization(access: .denied))
        await #expect(throws: PlacesError.notAuthorized(.denied)) { try await finding.value }
    }

    @Test("Cancelling the task stops the search")
    func cancelled() async throws {
        let source = granted()
        let locator = makeLocator(source)
        let finding = Task { try await locator.currentLocation() }
        await source.waitForLocationWatchers(count: 1)
        finding.cancel()
        await #expect(throws: PlacesError.cancelled) { try await finding.value }
        await source.waitForLocationWatchers(count: 0)
    }

    @Test("The locator asks for permission and reads it through its source")
    func authorization() async {
        let reduced = LocationAuthorization(access: .granted(.whileInUse), accuracy: .reduced)
        let source = ScriptedLocationSource(answer: reduced)
        let locator = makeLocator(source)
        #expect(await locator.authorization == .notDetermined)
        let answered = await locator.requestAuthorization(.whileInUse)
        #expect(answered == LocationAuthorization(access: .granted(.whileInUse), accuracy: .reduced))
        #expect(await locator.authorization == answered)
    }
}

@Suite("The scripted source", .timeLimit(.minutes(1)))
struct ScriptedLocationSourceTests {
    @Test("It asks only while the system could, and going to always returns the permission as it was")
    func asking() async {
        let source = ScriptedLocationSource(answer: LocationAuthorization(access: .granted(.whileInUse)))
        #expect(await source.requestAuthorization(.whileInUse) == LocationAuthorization(access: .granted(.whileInUse)))
        #expect(await source.requestAuthorization(.whileInUse) == LocationAuthorization(access: .granted(.whileInUse)))

        let updates = source.authorizationUpdates()
        source.answer = LocationAuthorization(access: .granted(.always))
        #expect(await source.requestAuthorization(.always) == LocationAuthorization(access: .granted(.whileInUse)))
        #expect(await source.authorization == LocationAuthorization(access: .granted(.always)))
        var iterator = updates.makeAsyncIterator()
        #expect(await iterator.next() == LocationAuthorization(access: .granted(.whileInUse)))
        #expect(await iterator.next() == LocationAuthorization(access: .granted(.always)))

        source.setAuthorization(LocationAuthorization(access: .granted(.whileInUse)))
        #expect(await source.requestAuthorization(.always) == LocationAuthorization(access: .granted(.whileInUse)))
        #expect(source.authorizationRequests == [.whileInUse, .whileInUse, .always, .always])
    }

    @Test("A new location stream starts with the last location, and none goes out without permission")
    func locations() async {
        let here = location(Places.square, at: testStartDate)
        let source = ScriptedLocationSource(authorization: LocationAuthorization(access: .denied), location: here)
        var denied = source.locationUpdates().makeAsyncIterator()
        source.report(here)
        source.setAuthorization(LocationAuthorization(access: .granted(.whileInUse)))
        #expect(await denied.next() == .authorizationChanged(LocationAuthorization(access: .granted(.whileInUse))))

        var granted = source.locationUpdates().makeAsyncIterator()
        #expect(await granted.next() == .location(here))
        source.reportUnavailable()
        #expect(await granted.next() == .unavailable)
        source.finishLocationUpdates()
        #expect(await granted.next() == nil)
        await source.waitForLocationWatchers(count: 0)
    }

    @Test("Only watched regions report, and the source keeps what it watches, with the side reported last")
    func regions() async {
        let leftOver = Region(center: Places.station, radius: .meters(200))
        let source = ScriptedLocationSource(monitored: ["left-over": MonitoredRegion(region: leftOver)])
        #expect(await source.monitoredRegions == ["left-over": MonitoredRegion(region: leftOver)])
        let home = Region(center: Places.square, radius: .meters(150))
        await source.startMonitoring(home, identifier: "home")
        await source.stopMonitoring("left-over")
        #expect(await source.monitoredRegions == ["home": MonitoredRegion(region: home)])

        var updates = source.regionUpdates().makeAsyncIterator()
        #expect(source.report(.inside, for: "left-over", at: testStartDate) == false)
        #expect(source.report(.inside, for: "home", at: testStartDate))
        #expect(await updates.next() == RegionUpdate(identifier: "home", state: .inside, date: testStartDate))
        #expect(source.regionWatcherCount == 1)
        #expect(await source.monitoredRegions["home"] == MonitoredRegion(
            region: home,
            state: .inside,
            date: testStartDate
        ))

        // Watching it again starts it over.
        await source.startMonitoring(home, identifier: "home")
        #expect(await source.monitoredRegions["home"] == MonitoredRegion(region: home))
    }

    @Test("Reports held for a launch go to the region streams open at the first use, and to no one before")
    func reportsAtLaunch() async {
        let home = Region(center: Places.square, radius: .meters(150))
        let kept = MonitoredRegion(region: home, state: .outside, date: testStartDate)
        let woke = RegionUpdate(identifier: "home", state: .inside, date: testStartDate.addingTimeInterval(60))
        let stray = RegionUpdate(identifier: "gone", state: .inside, date: testStartDate)

        let listening = ScriptedLocationSource(monitored: ["home": kept], reportsAtLaunch: [stray, woke])
        var updates = listening.regionUpdates().makeAsyncIterator()
        #expect(await updates.next() == woke)
        #expect(await listening.monitoredRegions["home"]?.state == .inside)

        let asking = ScriptedLocationSource(monitored: ["home": kept], reportsAtLaunch: [woke])
        #expect(await asking.monitoredRegions == ["home": kept])
        #expect(await asking.monitoredRegions["home"]?.state == .inside)
        var late = asking.regionUpdates().makeAsyncIterator()
        asking.report(.outside, for: "home", at: testStartDate.addingTimeInterval(120))
        #expect(await late.next()?.state == .outside)
    }

    @Test("A change goes out with the source free, so a stream's consumer can use the source as it's handed the change")
    func handingOutLeavesTheSourceFree() async throws {
        let denied = LocationAuthorization(access: .denied)
        let source = ScriptedLocationSource(authorization: LocationAuthorization(access: .granted(.whileInUse)))
        // A permission stream is handed a change before the location streams, so its consumer having the change shows
        // that the change is going out. The stream stays with its consumer, which is stopped only once the test has
        // passed: stopping it takes the source's lock, which a source stuck handing out would never let go.
        let changeWentOut = DispatchSemaphore(value: 0)
        let watcher = Task {
            for await authorization in source.authorizationUpdates() where authorization == denied {
                changeWentOut.signal()
            }
        }
        // A consumer being cancelled has its task's state locked while it stops watching, which takes the source's
        // lock, and a change handed to it meanwhile waits for that state. Raising the consumer's priority locks its
        // state the same way while its escalation handler runs, so the handler stands in for that consumer, at a set
        // moment: it uses the source once the change is going out.
        let handlerRuns = DispatchSemaphore(value: 0)
        let consumer = Task(priority: .low) {
            await withTaskPriorityEscalationHandler {
                var updates = source.locationUpdates().makeAsyncIterator()
                return await updates.next()
            } onPriorityEscalated: { _, _ in
                handlerRuns.signal()
                changeWentOut.wait()
                _ = source.locationWatcherCount
            }
        }
        await source.waitForLocationWatchers(count: 1)
        await source.waitUntilHandled()

        let (ends, end) = AsyncStream.makeStream(of: Void.self)
        Thread.detachNewThread {
            consumer.escalatePriority(to: .high)
            end.yield()
        }
        Thread.detachNewThread {
            handlerRuns.wait()
            source.setAuthorization(denied)
            end.yield()
        }
        // Were the change handed out under the source's lock, each thread would wait for the other: neither would end,
        // and the time limit would stop this wait.
        var ended = 0
        for await _ in ends {
            ended += 1
            if ended == 2 { break }
        }
        try #require(ended == 2)
        #expect(await consumer.value == .authorizationChanged(denied))
        watcher.cancel()
    }

    @Test("A reader of the locations can stop while a location is handed to it")
    func aReaderCanStopWhileALocationIsHandedToIt() async {
        let source = ScriptedLocationSource(authorization: LocationAuthorization(access: .granted(.whileInUse)))
        let here = location(Places.square, at: testStartDate)
        #expect(await readerStops(reading: source.locationUpdates()) { source.report(here) })
        #expect(source.locationWatcherCount == 0)
    }

    @Test("A reader of the permission can stop while a change is handed to it")
    func aReaderCanStopWhileAPermissionIsHandedToIt() async {
        let source = ScriptedLocationSource()
        #expect(await readerStops(reading: source.authorizationUpdates()) {
            source.setAuthorization(LocationAuthorization(access: .granted(.whileInUse)))
        })
    }

    @Test("A reader of the regions can stop while a region's report is handed to it")
    func aReaderCanStopWhileARegionReportIsHandedToIt() async {
        let home = Region(center: Places.square, radius: .meters(150))
        let source = ScriptedLocationSource(monitored: ["home": MonitoredRegion(region: home)])
        #expect(await readerStops(reading: source.regionUpdates()) {
            source.report(.inside, for: "home", at: testStartDate)
        })
        #expect(source.regionWatcherCount == 0)
    }
}
