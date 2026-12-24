import Foundation
import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// Picking a place to send, or sharing where the person is for a while: the current location chosen first; a place
/// nearby chosen by its row, with the map on it; a search's matches in place of the rows, a match chosen ending the
/// search; nothing matching; sharing live for a length of time; what goes into the conversation; what each state
/// writes (never a place, an address, a distance or what was typed); and its drawing in both directions and at the
/// largest text size.
@MainActor
struct PlacePickerPageTests {
    private let now = SampleChats.moment

    /// What a log must never hold: the places' names, addresses and distances, as each row shows them and in metres,
    /// and what the person typed.
    private var hidden: [String] {
        let places = SamplePlaces.nearby + SamplePlaces.elsewhere + [SamplePlaces.here]
        let away = SamplePlaces.nearby + SamplePlaces.elsewhere
        return places.flatMap { [$0.name, $0.address] } + ["lib", "Observatory"]
            + away.flatMap(Self.distanceWords)
    }

    /// `place`'s distance as its row shows it, in kilometres and in miles, and in metres, plain and grouped.
    private static func distanceWords(_ place: SamplePlace) -> [String] {
        let floor = Measurement(value: 1, unit: UnitLength.kilometers)
        let shown = ["en_IN", "en_US"].map(Locale.init(identifier:)).compactMap { locale in
            ShownDistance(place.distance, floor: floor, locale: locale).flatMap {
                DistanceFormat.words($0, width: .abbreviated, locale: locale).spokenEnglish
            }
        }
        let metres = Int(place.metres)
        return shown + ["\(metres)", metres.formatted(.number.locale(Locale(identifier: "en_IN"))), "\(metres) m"]
    }

    @Test("The current location is chosen first, and Send sends it as a place, the map on it")
    func currentLocation() {
        let picker = PlacePicker(.nearby)
        #expect(picker.chosen == SamplePlaces.here)
        #expect(picker.mapImage == ImageReference(id: "map-here"))
        #expect(picker.content(at: now) == .place(name: SamplePlaces.here.name, address: SamplePlaces.here.address))
    }

    @Test("A place nearby is chosen by its place in the nearby list, and the map moves to it")
    func choosePlace() {
        var picker = PlacePicker(.nearby)
        picker.choose(1, in: .nearby)
        let place = SamplePlaces.nearby[1]
        #expect(picker.chosen == place)
        #expect(picker.mapImage == ImageReference(id: "map-\(place.id)"))
        #expect(picker.content(at: now) == .place(name: place.name, address: place.address))
        picker.recentre()
        #expect(picker.mapImage == ImageReference(id: "map-here"), "the map comes back to where the person is")
        #expect(picker.chosen == place, "recentring moves the map, not the choice")
    }

    @Test("While searching the matches take the rows' place, and choosing one ends the search with it chosen")
    func search() {
        var picker = PlacePicker(.searching)
        #expect(picker.isSearching)
        #expect(picker.completions.map(\.id) == ["p-library", "p-library-cafe"])
        picker.choose(1, in: .completions)
        #expect(!picker.isSearching)
        #expect(picker.query.isEmpty)
        #expect(picker.chosen.id == "p-library-cafe")
    }

    @Test("A search that matches nothing shows no rows, and spaces alone aren't a search")
    func noResults() {
        let nothing = PlacePicker(.noResults)
        #expect(nothing.isSearching, "a search was typed")
        #expect(nothing.completions.isEmpty)
        var picker = PlacePicker(.nearby)
        picker.query = "   "
        #expect(!picker.isSearching)
    }

    @Test("Sharing live offers its lengths and sends where the person is until the length chosen runs out")
    func live() {
        var picker = PlacePicker(.liveSharing)
        #expect(picker.isChoosingLength)
        #expect(picker.lengthIndex == 1)
        #expect(picker.content(at: now) == .liveLocation(until: now.addingTimeInterval(60 * 60), updated: now))
        picker.lengthIndex = 2
        #expect(picker.content(at: now) == .liveLocation(until: now.addingTimeInterval(8 * 60 * 60), updated: now))
        picker.stopChoosingLength()
        #expect(!picker.isChoosingLength)
        picker.shareLive()
        #expect(picker.lengthIndex == 0, "sharing live starts at the shortest length")
        picker.stopChoosingLength()
        #expect(picker.content(at: now) == .place(name: SamplePlaces.here.name, address: SamplePlaces.here.address))
    }

    @Test("Each state is drawn loaded, and nothing written carries a place, an address or what was typed",
          arguments: PlacePickerState.allCases)
    func states(state: PlacePickerState) {
        let entries = PageChecks.entries(of: NavigationStack { PlacePickerPage(state: state) })
        let written = PageChecks.written(entries, in: PlacePickerTemplateEvents.category)
        #expect(written.first { $0.level == .notice } == Written(.notice, "appeared phase=loaded"))
        PageChecks.expectNothingPrivate(in: entries, hiding: hidden)
    }

    @Test(
        "Each state draws inside a phone's screen, left to right and right to left",
        arguments: PlacePickerState.allCases
    )
    func draws(state: PlacePickerState) throws {
        try PhoneScreen.expectDraws(PlacePickerPage(state: state))
    }

    @Test("At the largest text size the picker still draws inside a phone's screen, in both directions")
    func largestText() throws {
        try PhoneScreen.expectDraws(
            PlacePickerPage(state: .liveSharing).environment(\.dynamicTypeSize, .accessibility5)
        )
    }

    @Test("VoiceOver reads the page as its template's container")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: PlacePickerPage(state: .placeChosen).frame(width: PhoneScreen.width, height: PhoneScreen.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
    }
}
