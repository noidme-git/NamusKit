import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The place-picker template: what choosing a place, by its list, a live length and recentring write and do, how tall
/// its panel is at each text size, what it shows while people search, that searching never takes the app's map down,
/// and its layout in both directions and at the largest text size.
@MainActor
struct PlacePickerTemplateTests {
    @Test("The events write each place chosen, by list and position, each live length and each recentre, at info")
    func entries() {
        let log = ComponentLog()
        let events = PlacePickerTemplateEvents(log: log.log)
        events.placeChosen(.nearby, index: 2)
        events.liveLengthChosen(index: 1)
        events.recentred()
        #expect(log.written == [
            Written(.info, "placeChosen list=nearby index=2"),
            Written(.info, "liveLengthChosen index=1"),
            Written(.info, "recentred")
        ])
        #expect(log.sink.entries.allSatisfy { $0.category == PlacePickerTemplateEvents.category })
        #expect(log.sink.entries.allSatisfy { Written.hasEntryShape($0.message) })
    }

    @Test("Through its proxy, a place is written and passed to the app with its list, so each list counts from 0")
    func proxyChooses() throws {
        let log = ComponentLog()
        let kept = KeptPlacePickerProxy()
        let places = HeldValue<[String]>([])
        let lengths = HeldValue<[Int]>([])
        // Held to the end: a view let go of disappears, and writes so.
        let stage = Stage(
            PlacePickerTemplate {
                Color.clear
            } places: { picker in
                kept.keep(picker)
            } choose: { list, index in
                places.value.append("\(list) \(index)")
            } chooseLiveLength: { index in
                lengths.value.append(index)
            }
            .frame(width: 390, height: 640)
            .log(log.log)
        )
        let picker = try #require(kept.proxy)
        picker.choose(0, in: .current)
        picker.choose(0, in: .completions)
        picker.choose(3, in: .nearby)
        picker.chooseLiveLength(0)
        #expect(places.value == ["current 0", "completions 0", "nearby 3"])
        #expect(lengths.value == [0])
        let written = log.sink.entries.filter { $0.category == PlacePickerTemplateEvents.category }
        #expect(written.map(Written.init) == [
            Written(.notice, "appeared phase=loaded"),
            Written(.info, "placeChosen list=current index=0"),
            Written(.info, "placeChosen list=completions index=0"),
            Written(.info, "placeChosen list=nearby index=3"),
            Written(.info, "liveLengthChosen index=0")
        ])
        withExtendedLifetime(stage) {}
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

    @Test("The panel takes the theme's share of the screen under the map, and all of it while people search")
    func panelHeight() {
        #expect(PlacePickerTemplateLook.panelHeight(in: 640, isSearching: false, share: 0.5) == 320)
        #expect(PlacePickerTemplateLook.panelHeight(in: 640, isSearching: false, share: 0.75) == 480)
        #expect(PlacePickerTemplateLook.panelHeight(in: 640, isSearching: true, share: 0.5) == 640)
    }

    @Test("At accessibility text sizes the panel takes three quarters of the screen: the map keeps a quarter, not half")
    func largerPanelAtLargeText() throws {
        func mapRows(at size: DynamicTypeSize) throws -> Int {
            let picker = PlacePickerTemplate {
                Color(ComponentDirection.red)
            } places: { _ in
                Text(verbatim: "Corner Café")
            }
            .frame(width: 390, height: 640)
            .environment(\.dynamicTypeSize, size)
            let rows = try #require(try TemplateDrawing.draw(picker).rowSpan(showing: ComponentDirection.red))
            return rows.count
        }
        // Within a few rows, which the sheet surface's edge may shade.
        let standard = try mapRows(at: .large)
        let largest = try mapRows(at: .accessibility5)
        #expect(abs(standard - 320) <= 8, "half of 640: \(standard)")
        #expect(abs(largest - 160) <= 8, "a quarter of 640: \(largest)")
    }

    @Test("Searching folds the app's map away without taking it down: built once, never gone, as people search, stop")
    func mapStaysBuilt() {
        let appearances = HeldValue(0)
        let departures = HeldValue(0)
        func picker(isSearching: Bool) -> some View {
            PlacePickerTemplate(isSearching: isSearching) {
                Color(ComponentDirection.red)
                    .onAppear { appearances.value += 1 }
                    .onDisappear { departures.value += 1 }
            } completions: { _ in
                Text(verbatim: "Corner Café")
            }
            .frame(width: 390, height: 640)
        }
        let stage = Stage(picker(isSearching: false))
        stage.show(picker(isSearching: true))
        stage.show(picker(isSearching: false))
        #expect(appearances.value == 1)
        #expect(departures.value == 0)
    }

    @Test("While people search, VoiceOver skips the folded map; otherwise it reads it")
    func foldedMapIsSkipped() {
        func applied(isSearching: Bool) -> [ViewAccessibility] {
            AppliedAccessibilityReading.values(
                in: PlacePickerTemplate(isSearching: isSearching) {
                    Color.clear
                }
                .frame(width: 390, height: 640)
            )
        }
        #expect(PlacePickerTemplateLook.map(isShown: false).isHidden)
        #expect(!PlacePickerTemplateLook.map(isShown: true).isHidden)
        #expect(applied(isSearching: true).contains(PlacePickerTemplateLook.map(isShown: false)))
        #expect(!applied(isSearching: false).contains(PlacePickerTemplateLook.map(isShown: false)))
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
                    Text(verbatim: Written.appText)
                } search: {
                    Text(verbatim: Written.appText)
                } places: { _ in
                    Text(verbatim: Written.appText)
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
        #expect(!log.sink.entries.contains { $0.message.contains(Written.appText) })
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
            Text(verbatim: "Corner Café · 200 m")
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
