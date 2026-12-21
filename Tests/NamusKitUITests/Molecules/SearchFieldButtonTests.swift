import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The search field's button form: it looks like the field and opens the app's search, as a home screen's header
/// does. VoiceOver reads it as "Search", a button, with the prompt as its value.
@MainActor
struct SearchFieldButtonTests {
    @Test("VoiceOver reads \"Search\", then the prompt as the value; activating it opens the app's search")
    func reading() {
        let accessibility = SearchFieldLook.buttonAccessibility(prompt: Text(verbatim: "Search for milk, bread"))
        #expect(accessibility.label == .words(.kit(KitWords.search)))
        #expect(AccessibilityWords(accessibility).label == "Search")
        #expect(accessibility.value == .given(Text(verbatim: "Search for milk, bread")), "the app's prompt, as given")
        #expect(accessibility.activation != nil, "activating it is the button's tap")
    }

    @Test("Drawn, it's one button read as \"Search\", which takes taps over the minimum area; its symbol is skipped")
    func drawn() {
        let button = SearchField(String("Search for milk, bread")) {}
        let applied = AppliedAccessibilityReading.values(in: button)
        #expect(applied.contains(SearchFieldLook.buttonAccessibility(prompt: Text(verbatim: "Search for milk, bread"))))
        #expect(applied.contains(ButtonChromeLook.labelAccessibility))
        #expect(applied.contains(.hidden), "the magnifying glass is decoration")
        #expect(!applied.contains(SearchFieldLook.fieldAccessibility), "no text field: nothing to type into here")
    }

    @Test("Activating it writes \"opened\", never the prompt, then runs the app's action")
    func opens() throws {
        let log = ComponentLog()
        var opened = 0
        let button = SearchField(String("Search for milk, bread")) { opened += 1 }.log(log.log)
        try DrawnAccessibility(button).activate(named: "Search")
        #expect(opened == 1)
        #expect(log.written == [LogCoverageTests.Written(.info, "opened")])
        #expect(log.sink.entries.allSatisfy { !$0.message.contains("milk") })
    }

    @Test("Its accessories come after it, by name, and write their own place")
    func accessories() throws {
        let log = ComponentLog()
        var scanned = 0
        let button = SearchField(String("Search for milk, bread"), accessories: [
            SearchField.Accessory(String("Scan"), systemImage: "barcode.viewfinder") { scanned += 1 }
        ]) {}
        let names = AppliedAccessibilityReading.values(in: button).compactMap { $0.label.words?.spokenEnglish }
        #expect(names == ["Search", "Scan"])
        try DrawnAccessibility(button.log(log.log)).activate(named: "Scan")
        #expect(scanned == 1)
        #expect(log.written == [
            LogCoverageTests.Written(.info, "tapped style=borderless role=none"),
            LogCoverageTests.Written(.info, "accessoryTapped index=0")
        ])
    }

    @Test("With keyboard focus it draws the theme's focus ring, as every kit control does; without it, none")
    func focusRing() throws {
        func ringPixels(isFocused: Bool) throws -> Int {
            let view = SearchField(String("Search for milk, bread")) {}
                .frame(width: 300)
                .forcingAccessibility(isFocused ? .keyboardFocus : [])
                .padding(4)
                .theme(.solid)
                .environment(\.colorScheme, .light)
            let pixels = try #require(OffscreenDrawing.image(of: view, scale: 2).flatMap(Pixels.init))
            let ring = FocusRingLook.color(in: Theme.solid.palette(for: .light), borders: Theme.solid.borders)
            return pixels.count(of: ring, inColumns: 0..<pixels.width)
        }
        #expect(try ringPixels(isFocused: true) > ringPixels(isFocused: false))
    }

    @Test("The magnifying glass leads and the accessories trail, in both directions, in every theme",
          arguments: Theme.Family.allCases, ComponentDirection.directions)
    func mirrors(family: Theme.Family, direction: LayoutDirection) throws {
        let palette = family.theme.palette(for: .light)
        let button = SearchField(String("Search"), accessories: [
            SearchField.Accessory(String("Camera"), systemImage: "camera") {}
        ]) {}
        .frame(width: 300)
        try ComponentDirection.expect(palette.icon, before: palette.accent.text, in: button, family: family,
                                      direction: direction)
    }

    @Test("It draws inside its frame in every theme and both directions",
          arguments: Theme.Family.allCases, ComponentDirection.directions)
    func draws(family: Theme.Family, direction: LayoutDirection) throws {
        let buttons = VStack {
            SearchField(String("Search for milk, bread")) {}
            SearchField(String("Search"), accessories: [
                SearchField.Accessory(String("Camera"), systemImage: "camera") {}
            ]) {}
        }
        try ComponentDirection.expectDraws(buttons, width: 300, height: 120, family: family, direction: direction)
    }
}
