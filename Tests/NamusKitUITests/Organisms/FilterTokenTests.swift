import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct FilterTokenTests {
    @Test("Its X is read as Remove filter, then the filter's words, and Voice Control answers to that and to Remove")
    func words() {
        let applied = AppliedAccessibilityReading.values(in: FilterToken(String("Red")) {})
        let words = applied.map(AccessibilityWords.init)
        let remove = words.first { $0.label == "Remove filter Red" }
        #expect(remove?.inputLabels == ["Remove filter Red", "Remove Red"])
        #expect(remove?.value == nil)
    }

    /// A price range's token showed "Price", and its X said "Remove filter Price"; titled by its value, its X keeps
    /// the facet's name, which Voice Control can be told, and its words read with the facet first.
    @Test("Given a reading and a name, a token reads the words given and its X is named by the name")
    func readingAndName() {
        let reading = ViewAccessibility.Words.given(Text(verbatim: "Price, From 500 to 2,000"))
        let token = FilterToken(
            title: Text(verbatim: "500 – 2,000"),
            reading: reading,
            name: Text(verbatim: "Price"),
            systemImage: nil,
            id: "price"
        ) {}
        let applied = AppliedAccessibilityReading.values(in: token)
        #expect(applied.contains(FilterBarTests.removeButton(named: "Price")), "Remove filter Price, and Remove Price")
        #expect(!applied.contains(FilterBarTests.removeButton(named: "500 – 2,000")))
        #expect(applied.contains(ChipLook(isSelected: false).titleAccessibility(reading: reading)))
    }

    /// A rating's token said "4 and up" with nothing to say it was stars (owner item 39).
    @Test("Given a symbol, a token leads with it, hidden from VoiceOver, which reads the words given as before")
    func symbol() {
        let reading = ViewAccessibility.Words.given(Text(verbatim: "Rating, 4 and up"))
        func token(symbol: String?) -> FilterToken {
            FilterToken(
                title: Text(verbatim: "4 and up"),
                reading: reading,
                name: Text(verbatim: "Rating"),
                systemImage: symbol,
                id: "rating"
            ) {}
        }
        let starred = AppliedAccessibilityReading.values(in: token(symbol: "star.fill"))
        let plain = AppliedAccessibilityReading.values(in: token(symbol: nil))
        #expect(starred.filter { $0 == .hidden }.count == plain.filter { $0 == .hidden }.count + 1, "the star")
        #expect(starred.contains(ChipLook(isSelected: false).titleAccessibility(reading: reading)))
        #expect(starred.contains(FilterBarTests.removeButton(named: "Rating")))
    }

    /// The X is the kit's icon button, whose chrome draws the theme's focus ring and takes taps over the minimum area.
    @Test("Its X is a control with the icon button's chrome, which draws the keyboard's focus ring")
    func focusRing() {
        let applied = AppliedAccessibilityReading.values(in: FilterToken(String("Red")) {})
        #expect(applied.contains(ButtonChromeLook.labelAccessibility))
        #expect(FilterTokenLook.removeSymbol == "xmark")
    }

    @Test("Removing writes the facet's identifier redacted, never in the clear, then runs the app's remove")
    func remove() throws {
        let log = ComponentLog()
        var removed = 0
        FilterTokenLook.remove(id: "colour-red", events: FilterTokenEvents(log: log.log)) { removed += 1 }
        FilterTokenLook.remove(id: nil, events: FilterTokenEvents(log: log.log)) { removed += 1 }
        #expect(removed == 2)
        let entries = log.sink.entries
        #expect(entries.map(\.category) == ["ui.filter-token", "ui.filter-token"])
        let first = try #require(entries.first)
        #expect(first.level == .info)
        #expect(first.message.hasPrefix("removed facet="))
        #expect(!first.message.contains("colour-red"))
        #expect(entries.last?.message == "removed")
    }

    @Test(
        "Its words lead and its X trails, mirrored right to left, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: FilterToken(ComponentDirection.probe(ComponentDirection.red)) {},
            family: family,
            direction: direction
        )
    }

    @Test(
        "Its words in each script show whole beside the X, wrapping at the largest sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let width = textSize.isAccessibilitySize ? ScriptRenderingTests.labelWidth : nil
        let title = textSize.isAccessibilitySize ? sample.title : sample.label
        try ScriptRenderingTests.checkTitle(title, textSize: textSize, width: width) { title in
            FilterToken(title) {}
        }
    }
}
