import Foundation
import NamusKitCore
import NamusKitPlaces
import NamusKitTesting
import NamusKitUI
import Testing
@testable import NamusKitPlacesUI

@MainActor
@Suite("A place picker", .timeLimit(.minutes(1)))
struct PlacePickerModelTests {
    let world = World()

    /// A picker started with the device at home.
    func startedPicker(
        search: ScriptedPlaceSearch = ScriptedPlaceSearch(["": [.cafe, .park]]),
        precision: LocationPrecision = .district
    ) async -> PlacePickerModel {
        world.report(Spot.home)
        let picker = world.picker(search: search, precision: precision)
        await picker.start()
        return picker
    }

    // MARK: Where the person is

    @Test("Starting finds the location at the picker's precision, and searches nearby with only that")
    func startLocates() async {
        let search = ScriptedPlaceSearch(["": [.cafe, .park]])
        let picker = await startedPicker(search: search, precision: .neighborhood)
        let expected = location(Spot.home, at: world.clock.date).coarsened(to: .neighborhood)
        #expect(picker.currentLocation == expected)
        #expect(picker.permission == .authorized)
        #expect(picker.locationError == nil)
        #expect(picker.isLocating == false)
        #expect(search.requests.last == ScriptedPlaceSearch.Request(query: "", location: expected))
        #expect(picker.places == [.cafe, .park])
        #expect(picker.currentRegion == Region(center: expected.coordinate, radius: expected.accuracy))
    }

    @Test("Before the person is asked, starting neither asks nor locates, and searches without a location")
    func startDoesntAsk() async {
        let world = World(authorization: .notDetermined)
        let search = ScriptedPlaceSearch(["": [.cafe]])
        let picker = world.picker(search: search)
        await picker.start()
        #expect(world.source.authorizationRequests.isEmpty)
        #expect(picker.permission == .notDetermined)
        #expect(picker.currentLocation == nil)
        #expect(search.requests == [ScriptedPlaceSearch.Request(query: "", location: nil)])
        #expect(picker.places == [.cafe])
    }

    @Test("Asking for permission asks once, while in use, and locates when granted")
    func requestPermissionGranted() async {
        let world = World(authorization: .notDetermined, answer: granted)
        world.report(Spot.home)
        let picker = world.picker(search: ScriptedPlaceSearch())
        await picker.start()
        await picker.requestPermission()
        #expect(world.source.authorizationRequests == [.whileInUse])
        #expect(picker.permission == .authorized)
        #expect(picker.currentLocation == location(Spot.home, at: world.clock.date).coarsened(to: .district))
    }

    @Test("A refusal shows as not authorized, with the access")
    func requestPermissionDenied() async {
        let world = World(authorization: .notDetermined, answer: LocationAuthorization(access: .denied))
        let picker = world.picker(search: ScriptedPlaceSearch())
        await picker.start()
        await picker.requestPermission()
        #expect(picker.permission == .denied)
        #expect(picker.locationError == .notAuthorized(.denied))
        #expect(picker.currentLocation == nil)
    }

    @Test("No location in time shows as unavailable")
    func timeout() async {
        let picker = world.picker(search: ScriptedPlaceSearch())
        let started = Task { await picker.start() }
        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .seconds(15))
        await started.value
        #expect(picker.locationError == .locationUnavailable)
        #expect(picker.currentLocation == nil)
        #expect(picker.isLocating == false)
    }

    @Test("Taking the permission away forgets the location and a pick of it")
    func permissionTakenAway() async {
        let picker = await startedPicker()
        picker.chooseCurrentLocation()
        world.source.setAuthorization(LocationAuthorization(access: .denied))
        #expect(await eventually { picker.permission == .denied })
        #expect(picker.currentLocation == nil)
        #expect(picker.choice == nil)
        #expect(picker.locationError == .notAuthorized(.denied))
    }

    @Test("Granting the permission in Settings finds the location")
    func permissionGrantedLater() async {
        let world = World(authorization: LocationAuthorization(access: .denied))
        world.report(Spot.home)
        let picker = world.picker(search: ScriptedPlaceSearch())
        await picker.start()
        #expect(picker.currentLocation == nil)
        world.source.setAuthorization(granted)
        #expect(await eventually { picker.currentLocation != nil })
        #expect(picker.permission == .authorized)
    }

    // MARK: Precision

    @Test("A coarser precision coarsens the location at once, and drops a pick of it")
    func coarserPrecision() async {
        let picker = await startedPicker(precision: .neighborhood)
        let found = picker.currentLocation
        picker.chooseCurrentLocation()
        picker.precision = .district
        #expect(picker.currentLocation == found?.coarsened(to: .district))
        #expect(picker.choice == nil)
    }

    @Test("A finer precision finds the location again")
    func finerPrecision() async {
        let picker = await startedPicker(precision: .district)
        picker.precision = .exact
        #expect(picker.currentLocation == nil)
        #expect(await eventually { picker.currentLocation != nil })
        #expect(picker.currentLocation == location(Spot.home, at: world.clock.date))
    }

    @Test("A coarser precision while the location is found coarsens what's found, for the search and a pick")
    func coarserWhileLocating() async throws {
        let search = ScriptedPlaceSearch(["": [.cafe]])
        let picker = world.picker(search: search, precision: .exact)
        let started = Task { await picker.start() }
        await world.source.waitForLocationWatchers(count: 1)
        picker.precision = .district
        world.report(Spot.home)
        await started.value
        let expected = location(Spot.home, at: world.clock.date).coarsened(to: .district)
        #expect(picker.currentLocation == expected)
        #expect(search.requests.compactMap(\.location) == [expected])
        picker.chooseCurrentLocation()
        #expect(picker.choice == .currentLocation(expected))
    }

    @Test("A finer precision while the location is found looks again, and never shows the coarser one")
    func finerWhileLocating() async throws {
        let search = ScriptedPlaceSearch(["": [.cafe]])
        let picker = world.picker(search: search, precision: .district)
        let started = Task { await picker.start() }
        await world.source.waitForLocationWatchers(count: 1)
        picker.precision = .exact
        world.report(Spot.home)
        await started.value
        let exact = location(Spot.home, at: world.clock.date)
        #expect(picker.currentLocation == exact)
        #expect(search.requests.compactMap(\.location) == [exact])
        #expect(world.logged(.debug, "places-ui.picker", "Dropped a location found for an earlier request"))
    }

    @Test("A coarser precision while a location found after a permission change is under way coarsens it too")
    func coarserWhileRelocating() async throws {
        let world = World(authorization: LocationAuthorization(access: .denied))
        let search = ScriptedPlaceSearch()
        let picker = world.picker(search: search, precision: .exact)
        await picker.start()
        world.source.setAuthorization(granted)
        #expect(await eventually { picker.isLocating })
        picker.precision = .neighborhood
        world.report(Spot.home)
        #expect(await eventually { picker.currentLocation != nil })
        let expected = location(Spot.home, at: world.clock.date).coarsened(to: .neighborhood)
        #expect(picker.currentLocation == expected)
        #expect(await eventually { search.requests.count == 2 })
        #expect(search.requests.compactMap(\.location) == [expected])
    }

    @Test("Stopping cancels a \"Use my location\" search under way, so the device stops following the location")
    func stopCancelsLocate() async {
        let world = World(authorization: .notDetermined, answer: granted)
        let picker = world.picker(search: ScriptedPlaceSearch())
        await picker.start()
        let tapped = Task { await picker.locate() }
        await world.source.waitForLocationWatchers(count: 1)
        picker.stop()
        await world.source.waitForLocationWatchers(count: 0)
        await tapped.value
        #expect(picker.currentLocation == nil)
        #expect(picker.isLocating == false)
    }

    @Test("With Precise Location off, distances are rounded as coarsely as the location was measured")
    func reducedAccuracy() async {
        let world = World(authorization: LocationAuthorization(access: .granted(.whileInUse), accuracy: .reduced))
        world.report(Spot.home, accuracy: .kilometers(3))
        let picker = world.picker(search: ScriptedPlaceSearch(["": [.cafe, .park]]), precision: .exact)
        let started = Task { await picker.start() }
        // No location as accurate as exact asks comes: the most accurate recent one does, after the timeout.
        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .seconds(15))
        await started.value
        #expect(picker.permission == .limited)
        let park = ApproximateDistance(between: Spot.home, and: Spot.farAway, precision: .district)
        #expect(picker.distance(to: .park) == park)
        #expect(picker.distance(to: .cafe)?.isBelowFloor == true)
        #expect(picker.summaries.first?.distance == nil)
    }

    // MARK: What the screen shows

    @Test("Summaries carry each place's distance, rounded for the precision")
    func summaries() async {
        let picker = await startedPicker(precision: .exact)
        let summaries = picker.summaries
        #expect(summaries.map(\.id) == ["place-cafe", "place-park"])
        let expected = ApproximateDistance(between: Spot.home, and: Spot.farAway, precision: .exact)
        #expect(summaries[1].distance == expected.summaryDistance)
        #expect(picker.distance(to: .park) == expected)
    }

    @Test("Before the location is known, places show no distance")
    func noDistanceWithoutLocation() async {
        let world = World(authorization: .notDetermined)
        let picker = world.picker(search: ScriptedPlaceSearch(["": [.cafe]]))
        await picker.start()
        #expect(picker.summaries.map(\.distance) == [nil])
    }

    // MARK: Picking

    @Test("Picking a place or the location sets the choice; an unknown place or location is refused")
    func picking() async {
        let world = World(authorization: .notDetermined)
        let picker = world.picker(search: ScriptedPlaceSearch(["": [.cafe]]))
        await picker.start()
        picker.chooseCurrentLocation()
        #expect(picker.choice == nil)
        picker.choosePlace("nowhere")
        #expect(picker.choice == nil)
        picker.choosePlace(Place.cafe.id)
        #expect(picker.choice == .place(.cafe))

        let located = await startedPicker()
        located.chooseCurrentLocation()
        #expect(located.choice == located.currentLocation.map(PlaceChoice.currentLocation))
    }
}
