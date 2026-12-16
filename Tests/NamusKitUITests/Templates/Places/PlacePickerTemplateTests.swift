import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The place-picker template: what choosing a place, a live length and recentring write and do, how tall its panel
/// is, what it shows while people search, and its layout in both directions and at the largest text size.
@MainActor
struct PlacePickerTemplateTests {
    typealias Written = LogCoverageTests.Written

    @Test("The events write each place and live length chosen, by position, and each recentre, at info")
    func entries() {
        let log = ComponentLog()
        let events = PlacePickerTemplateEvents(log: log.log)
        events.placeChosen(index: 2)
        events.liveLengthChosen(index: 1)
        events.recentred()
        #expect(log.written == [
            Written(.info, "placeChosen index=2"),
            Written(.info, "liveLengthChosen index=1"),
            Written(.info, "recentred")
        ])
        #expect(log.sink.entries.allSatisfy { $0.category == PlacePickerTemplateEvents.category })
        #expect(log.sink.entries.allSatisfy { LogCoverageTests.hasEntryShape($0.message) })
    }

    @Test("Through its proxy, a place or a live length chosen is written by position and passed to the app")
    func proxyChooses() throws {
        let log = ComponentLog()
        let kept = KeptPlacePickerProxy()
        let places = HeldValue<[Int]>([])
        let lengths = HeldValue<[Int]>([])
        _ = Stage(
            PlacePickerTemplate {
                Color.clear
            } places: { picker in
                kept.keep(picker)
            } choose: { index in
                places.value.append(index)
            } chooseLiveLength: { index in
                lengths.value.append(index)
            }
            .frame(width: 390, height: 640)
            .log(log.log)
        )
        let picker = try #require(kept.proxy)
        #expect(!picker.isSearching)
        picker.choose(3)
        picker.chooseLiveLength(0)
        #expect(places.value == [3])
        #expect(lengths.value == [0])
        let written = log.sink.entries.filter { $0.category == PlacePickerTemplateEvents.category }
        #expect(written.map(Written.init) == [
            Written(.notice, "appeared phase=loaded"),
            Written(.info, "placeChosen index=3"),
            Written(.info, "liveLengthChosen index=0")
        ])
    }

    @Test("Recentring is written before the app recentres its map")
    func recentres() {
        let log = ComponentLog()
        var heard: [Written] = []
        PlacePickerTemplateLook.recentre(events: PlacePickerTemplateEvents(log: log.log)) {
            heard = log.written
        }
        #expect(heard == [Written(.info, "recentred")])
    }

    @Test("The panel takes half the screen under the map, as a sheet's medium height, and all of it while searching")
    func panelHeight() {
        #expect(PlacePickerTemplateLook.panelShare == 0.5)
        #expect(PlacePickerTemplateLook.panelHeight(in: 640, isSearching: false) == 320)
        #expect(PlacePickerTemplateLook.panelHeight(in: 640, isSearching: true) == 640)
    }

    @Test("Its recentre button is named in the kit's words")
    func recentreWords() {
        #expect(String(localized: PlacePickerTemplateLook.recentreWords) == "Show My Location")
    }

    @Test("Drawn under a log, it writes that it shows and goes, never the app's words")
    func drawn() {
        let log = ComponentLog()
        func picker(isShown: Bool) -> some View {
            Shown(isShown: isShown) {
                PlacePickerTemplate {
                    Text(verbatim: LogCoverageTests.appText)
                } search: {
                    Text(verbatim: LogCoverageTests.appText)
                } places: { _ in
                    Text(verbatim: LogCoverageTests.appText)
                } recentre: {}
                .frame(width: 390, height: 640)
            }
            .log(log.log)
        }
        let stage = Stage(picker(isShown: true))
        stage.show(picker(isShown: false))
        let written = log.sink.entries.filter { $0.category == PlacePickerTemplateEvents.category }
        #expect(written.map(Written.init) == [
            Written(.notice, "appeared phase=loaded"),
            Written(.notice, "disappeared")
        ])
        #expect(!log.sink.entries.contains { $0.message.contains(LogCoverageTests.appText) })
    }

    @Test(
        "While people search, the completions show in place of the map and the nearby places; else those show",
        arguments: [false, true]
    )
    func searching(isSearching: Bool) throws {
        let picker = PlacePickerTemplate(isSearching: isSearching) {
            Color(ComponentDirection.red)
        } completions: { _ in
            ComponentDirection.probe(ComponentDirection.blue)
        } places: { _ in
            Text(verbatim: "Nearby")
        }
        .frame(width: 390, height: 640)
        let map = try ComponentDirection.centre(
            of: ComponentDirection.red,
            in: picker,
            family: .solid,
            direction: .leftToRight
        )
        let completions = try ComponentDirection.centre(
            of: ComponentDirection.blue,
            in: picker,
            family: .solid,
            direction: .leftToRight
        )
        #expect((map != nil) == !isSearching)
        #expect((completions != nil) == isSearching)
    }

    @Test(
        "A place's parts lead: its first is on the left, or on the right right to left",
        arguments: ComponentDirection.directions
    )
    func placesLead(direction: LayoutDirection) throws {
        let picker = PlacePickerTemplate {
            Color.clear
        } places: { _ in
            HStack {
                ComponentDirection.probe(ComponentDirection.red)
                Spacer()
                ComponentDirection.probe(ComponentDirection.blue)
            }
        }
        .frame(width: 390, height: 640)
        try ComponentDirection.expect(
            ComponentDirection.red,
            before: ComponentDirection.blue,
            in: picker,
            family: .solid,
            direction: direction
        )
    }

    @Test("At the largest text size its panel and bar stay inside the screen")
    func largestText() throws {
        let picker = PlacePickerTemplate {
            Color.clear
        } search: {
            Text(verbatim: "Search for a place or address")
        } currentLocation: { _ in
            Text(verbatim: "Send your current location")
        } places: { _ in
            Text(verbatim: "Cafe Madras · 200 m")
        } bar: { _ in
            Text(verbatim: "Share live location for 15 minutes")
        } recentre: {}
        .environment(\.dynamicTypeSize, .accessibility5)
        try ComponentDirection.expectDraws(picker, width: 390, height: 640, family: .solid, direction: .leftToRight)
    }
}

/// The proxy a test's place picker gave its nearby places.
@MainActor
final class KeptPlacePickerProxy {
    /// The proxy the places were last given.
    var proxy: PlacePickerProxy?

    /// Keeps `proxy`, and returns nothing to draw.
    func keep(_ proxy: PlacePickerProxy) -> EmptyView {
        self.proxy = proxy
        return EmptyView()
    }
}
