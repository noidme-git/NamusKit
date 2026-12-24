import Foundation
import NamusKitCore
import NamusKitPlaces
import NamusKitTesting
import NamusKitUI
import Testing
@testable import NamusKitPlacesUI

@MainActor
@Suite("Searching in a place picker", .timeLimit(.minutes(1)))
struct PlacePickerSearchTests {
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

    @Test("Typing searches once, after the pause, for the latest text, trimmed")
    func debounce() async {
        let search = ScriptedPlaceSearch(["cafe": [.cafe]])
        let picker = await startedPicker(search: search)
        picker.searchText = "ca"
        picker.searchText = "caf"
        picker.searchText = " cafe "
        #expect(picker.isSearching)
        await world.clock.waitForSleepers(count: 1)
        #expect(await eventually { world.clock.sleeperCount == 1 })
        world.clock.advance(by: .milliseconds(300))
        #expect(await eventually { !picker.isSearching })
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
        #expect(await eventually { picker.places == [.cafe] && !picker.isSearching })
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
        #expect(await eventually { picker.searchError == nil })
        #expect(picker.places == [.park])
    }

    @Test("Stopping cancels a search the app's search is working on")
    func stopCancelsSearchUnderWay() async {
        let search = ScriptedPlaceSearch()
        let picker = await startedPicker(search: search)
        search.hold("zoo")
        picker.searchText = "zoo"
        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .milliseconds(300))
        #expect(await eventually { search.requests.last?.query == "zoo" })
        picker.stop()
        #expect(await eventually { search.cancelled == ["zoo"] })
        #expect(picker.isSearching == false)
        #expect(picker.searchError == nil)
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
}
