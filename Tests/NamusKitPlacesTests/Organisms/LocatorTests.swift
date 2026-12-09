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
        ScriptedLocationSource(permission: LocationPermission(access: .granted(.whileInUse)))
    }

    @Test("A recent location is coarsened to a city's precision by default")
    func cityByDefault() async throws {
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
        #expect(source.permissionRequests == [.whileInUse])
    }

    @Test("When the person says no, the locator throws their answer")
    func personSaysNo() async throws {
        let source = ScriptedLocationSource(answer: LocationPermission(access: .denied))
        await #expect(throws: PlacesError.notPermitted(.denied)) { try await makeLocator(source).currentLocation() }
        #expect(source.locationWatcherCount == 0)
    }

    @Test("Without permission, the locator throws the access without asking", arguments: [
        LocationPermission.Access.denied, .restricted, .servicesOff
    ])
    func withoutPermission(access: LocationPermission.Access) async {
        let source = ScriptedLocationSource(permission: LocationPermission(access: access))
        await #expect(throws: PlacesError.notPermitted(access)) { try await makeLocator(source).currentLocation() }
        #expect(source.permissionRequests.isEmpty)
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
        source.setPermission(LocationPermission(access: .denied))
        await #expect(throws: PlacesError.notPermitted(.denied)) { try await finding.value }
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
    func permission() async {
        let approximate = LocationPermission(access: .granted(.whileInUse), accuracy: .reduced)
        let source = ScriptedLocationSource(answer: approximate)
        let locator = makeLocator(source)
        #expect(await locator.permission == .notDetermined)
        let answered = await locator.requestPermission(.whileInUse)
        #expect(answered == LocationPermission(access: .granted(.whileInUse), accuracy: .reduced))
        #expect(await locator.permission == answered)
    }
}

@Suite("The scripted source", .timeLimit(.minutes(1)))
struct ScriptedLocationSourceTests {
    @Test("It asks only while the system could, and going to always returns the permission as it was")
    func asking() async {
        let source = ScriptedLocationSource(answer: LocationPermission(access: .granted(.whileInUse)))
        #expect(await source.requestPermission(.whileInUse) == LocationPermission(access: .granted(.whileInUse)))
        #expect(await source.requestPermission(.whileInUse) == LocationPermission(access: .granted(.whileInUse)))

        let updates = source.permissionUpdates()
        source.answer = LocationPermission(access: .granted(.always))
        #expect(await source.requestPermission(.always) == LocationPermission(access: .granted(.whileInUse)))
        #expect(await source.permission == LocationPermission(access: .granted(.always)))
        var iterator = updates.makeAsyncIterator()
        #expect(await iterator.next() == LocationPermission(access: .granted(.whileInUse)))
        #expect(await iterator.next() == LocationPermission(access: .granted(.always)))

        source.setPermission(LocationPermission(access: .granted(.whileInUse)))
        #expect(await source.requestPermission(.always) == LocationPermission(access: .granted(.whileInUse)))
        #expect(source.permissionRequests == [.whileInUse, .whileInUse, .always, .always])
    }

    @Test("A new location stream starts with the last location, and none goes out without permission")
    func locations() async {
        let here = location(Places.square, at: testStartDate)
        let source = ScriptedLocationSource(permission: LocationPermission(access: .denied), location: here)
        var denied = source.locationUpdates().makeAsyncIterator()
        source.report(here)
        source.setPermission(LocationPermission(access: .granted(.whileInUse)))
        #expect(await denied.next() == .permissionChanged(LocationPermission(access: .granted(.whileInUse))))

        var granted = source.locationUpdates().makeAsyncIterator()
        #expect(await granted.next() == .location(here))
        source.reportUnavailable()
        #expect(await granted.next() == .unavailable)
        source.finishLocationUpdates()
        #expect(await granted.next() == nil)
        await source.waitForLocationWatchers(count: 0)
    }

    @Test("Only watched regions report, and the source keeps what it watches")
    func regions() async {
        let leftOver = Region(center: Places.station, radius: .meters(200))
        let source = ScriptedLocationSource(monitored: ["left-over": leftOver])
        #expect(await source.monitoredIdentifiers == ["left-over"])
        let home = Region(center: Places.square, radius: .meters(150))
        await source.startMonitoring(home, identifier: "home")
        await source.stopMonitoring("left-over")
        #expect(source.monitoredRegions == ["home": home])

        var updates = source.regionUpdates().makeAsyncIterator()
        #expect(source.report(.inside, for: "left-over", at: testStartDate) == false)
        #expect(source.report(.inside, for: "home", at: testStartDate))
        #expect(await updates.next() == RegionUpdate(identifier: "home", state: .inside, date: testStartDate))
        #expect(source.regionWatcherCount == 1)
    }
}
