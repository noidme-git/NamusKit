import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct SortMenuTests {
    static let options = ["relevance", "priceAscending", "newest"].map {
        SortMenu.Option(id: $0, title: Text(verbatim: $0))
    }

    @Test("VoiceOver reads it as Sort with the order chosen as its value; Voice Control answers to Sort")
    func words() {
        let chosen = AccessibilityWords(SortMenuLook.accessibility(chosen: Text(verbatim: "Relevance")))
        #expect(chosen.label == "Sort")
        #expect(chosen.value == "Relevance")
        #expect(chosen.inputLabels == ["Sort"])
        #expect(chosen.actionNames.isEmpty)
        let none = AccessibilityWords(SortMenuLook.accessibility(chosen: nil))
        #expect(none.value == nil)
    }

    @Test("As drawn, the menu carries its words, with the order chosen")
    func drawn() {
        let menu = SortMenu(options: Self.options, selection: .constant("newest"))
        let applied = AppliedAccessibilityReading.values(in: menu)
        #expect(applied.contains(SortMenuLook.accessibility(chosen: Text(verbatim: "newest"))))
    }

    @Test("Choosing writes the order's place in the list, never its words, then sets it; one not listed says so")
    func choosing() {
        let log = ComponentLog()
        let events = SortMenuEvents(log: log.log)
        let selection = HeldValue("relevance")
        SortMenuLook.choose("newest", in: Self.options, selection: selection.binding, events: events)
        #expect(selection.value == "newest")
        SortMenuLook.choose("rating", in: Self.options, selection: selection.binding, events: events)
        #expect(selection.value == "rating")
        events.changed(index: SortMenuLook.index(of: "priceAscending", in: Self.options))
        #expect(log.written == [
            LogCoverageTests.Written(.info, "chosen index=2"),
            LogCoverageTests.Written(.info, "chosen listed=false"),
            LogCoverageTests.Written(.debug, "selection index=1")
        ])
    }

    @Test(
        "Its symbol leads and the order chosen trails: on the right left to right, the left right to left, every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: false,
            in: SortMenuLabel(chosen: ComponentDirection.probe(ComponentDirection.red)),
            family: family,
            direction: direction
        )
    }

    @Test(
        "The order chosen, in each script, shows whole beside the symbol, wrapping at the largest sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let width = textSize.isAccessibilitySize ? ScriptRenderingTests.labelWidth : nil
        let title = textSize.isAccessibilitySize ? sample.title : sample.label
        try ScriptRenderingTests.checkTitle(title, textSize: textSize, width: width) { title in
            SortMenuLabel(chosen: title)
        }
        try ComponentScripts.expectInside(SortMenuLabel(chosen: nil), textSize: textSize)
    }
}
