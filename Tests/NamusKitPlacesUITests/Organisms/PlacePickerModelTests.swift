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
        await waitUntil { picker.permission == .denied }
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
        await waitUntil { picker.currentLocation != nil }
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
        await waitUntil { picker.currentLocation != nil }
        #expect(picker.currentLocation == location(Spot.home, at: world.clock.date))
    }

    // MARK: Searching

    @Test("Typing searches once, after the pause, for the latest text, trimmed")
    func debounce() async {
        let search = ScriptedPlaceSearch(["cafe": [.cafe]])
        let picker = await startedPicker(search: search)
        picker.searchText = "ca"
        picker.searchText = "caf"
        picker.searchText = " cafe "
        #expect(picker.isSearching)
        await settle()
        #expect(world.clock.sleeperCount == 1)
        world.clock.advance(by: .milliseconds(300))
        await waitUntil { !picker.isSearching }
        #expect(search.requests.map(\.query) == ["", "cafe"])
        #expect(picker.places == [.cafe])
    }

    @Test("Spaces alone don't search again")
    func whitespace() async {
        let search = ScriptedPlaceSearch()
        let picker = await startedPicker(search: search)
        picker.searchText = "   "
        #expect(picker.isSearching == false)
        await settle()
        #expect(search.requests.count == 1)
    }

    @Test("The results of a search typed past are dropped, even when they come last")
    func staleResults() async {
        let search = ScriptedPlaceSearch(["a": [.park], "ab": [.cafe]])
        let picker = await startedPicker(search: search)
        search.hold("a")
        picker.searchText = "a"
        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .milliseconds(300))
        #expect(await eventually { search.requests.last?.query == "a" })
        picker.searchText = "ab"
        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .milliseconds(300))
        await waitUntil { picker.places == [.cafe] && !picker.isSearching }
        search.release("a")
        await settle()
        #expect(picker.places == [.cafe])
        #expect(world.logged(.debug, "places-ui.picker", "Dropped the results of a search the person typed past"))
    }

    @Test("A place listed twice shows once")
    func duplicates() async {
        let search = ScriptedPlaceSearch(["": [.cafe, .park, .cafe]])
        let picker = await startedPicker(search: search)
        #expect(picker.places == [.cafe, .park])
        #expect(world.logged(.warning, "places-ui.picker", "Left out 1 places the search listed twice"))
    }

    @Test("A failed search shows as failed, and the next that works clears it")
    func failedSearch() async {
        let search = ScriptedPlaceSearch(["park": [.park]])
        search.setFailing(true)
        let picker = await startedPicker(search: search)
        #expect(picker.searchError == .searchFailed)
        search.setFailing(false)
        picker.searchText = "park"
        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .milliseconds(300))
        await waitUntil { picker.searchError == nil }
        #expect(picker.places == [.park])
    }

    @Test("Stopping cancels a search on its way")
    func stopCancels() async {
        let search = ScriptedPlaceSearch()
        let picker = await startedPicker(search: search)
        picker.searchText = "zoo"
        await world.clock.waitForSleepers(count: 1)
        picker.stop()
        #expect(await eventually { world.clock.sleeperCount == 0 })
        world.clock.advance(by: .seconds(1))
        await settle()
        #expect(search.requests.map(\.query) == [""])
        #expect(picker.isSearching == false)
    }

    // MARK: What the screen shows

    @Test("Summaries carry each place's distance, rounded for the precision")
    func summaries() async {
        let picker = await startedPicker(precision: .exact)
        let summaries = picker.summaries
        #expect(summaries.map(\.id) == ["place-cafe", "place-park"])
        let expected = DistanceDisplay(between: Spot.home, and: Spot.farAway, precision: .exact)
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
