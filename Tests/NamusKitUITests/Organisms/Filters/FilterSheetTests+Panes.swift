import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A filter sheet in two panes: the facets' names in a rail, each with how many of its choices are made, beside the
/// chosen facet's options; stacked at accessibility sizes.
extension FilterSheetTests {
    private typealias Entry = Written

    static let brand = FilterFacet(
        id: "brand",
        title: Text(verbatim: "Brand"),
        kind: .options(
            ["One", "Two", "Three"].map { FilterFacet.Option(id: $0, title: Text(verbatim: $0)) },
            allowsMultiple: true
        )
    )

    /// Two brands chosen, and the rating.
    static func panesChoice() -> FilterSelection {
        var selection = FilterSelection()
        selection.set(.options(["One", "Two"]), for: brand)
        selection.set(.minimumRating(4), for: rating)
        return selection
    }

    /// A sheet of the brand, the rating and the switch, in two panes, at `textSize`, writing to `log`.
    static func panes(textSize: DynamicTypeSize = .large, log: ComponentLog = ComponentLog()) -> some View {
        FilterSheet([brand, rating, verified], selection: .constant(panesChoice()), resultCount: 12) {}
            .filterSheetStyle(.panes)
            .frame(width: 400, height: 640)
            .environment(\.dynamicTypeSize, textSize)
            .log(log.log)
    }

    @Test("A facet's count is how many of its options are chosen, or one for a range, a rating or a switch turned on")
    func chosenCount() {
        let selection = Self.panesChoice()
        #expect(FilterSheetLook.chosenCount(in: selection, facet: Self.brand) == 2)
        #expect(FilterSheetLook.chosenCount(in: selection, facet: Self.rating) == 1)
        #expect(FilterSheetLook.chosenCount(in: selection, facet: Self.verified) == 0, "nothing chosen")
    }

    @Test("The facet open is the one chosen in the rail while the sheet offers it, else the first")
    func openFacet() {
        let facets = [Self.brand, Self.rating]
        #expect(FilterSheetLook.openFacet("rating", in: facets)?.id == "rating")
        #expect(FilterSheetLook.openFacet(nil, in: facets)?.id == "brand")
        #expect(FilterSheetLook.openFacet("gone", in: facets)?.id == "brand", "a facet the app took away")
        #expect(FilterSheetLook.openFacet(nil, in: []) == nil)
    }

    /// Voice Control named a facet with choices made by its count too, "Brand, 2 chosen", so "Tap Brand", the name
    /// shown, stopped working once anything in Brand was chosen.
    @Test("A facet in the rail reads its name, then how many are chosen in it; Voice Control answers to the name")
    func railWords() {
        let chosen = FilterSheetLook.railEntryAccessibility(title: Text(verbatim: "Brand"), chosenCount: 2)
        #expect(AccessibilityWords(chosen).label == "Brand, 2 chosen")
        #expect(AccessibilityWords(chosen).inputLabels == ["Brand"], "the name alone, as the rail shows it")
        let none = FilterSheetLook.railEntryAccessibility(title: Text(verbatim: "Brand"), chosenCount: 0)
        #expect(AccessibilityWords(none).label == "Brand")
        #expect(AccessibilityWords(none).inputLabels.isEmpty, "its label is the name already")
    }

    /// The sheet showed its facets one under another whatever the app asked for.
    @Test("In two panes the facets are a rail beside the open one's options, the rail read first, the first open")
    func panesDrawn() {
        let applied = AppliedAccessibilityReading.values(in: Self.panes())
        #expect(applied.contains(RailSplitLook.entryAccessibility(index: 0, count: 3, isChosen: true)))
        #expect(applied.contains(RailSplitLook.entryAccessibility(index: 2, count: 3, isChosen: false)))
        let brand = FilterSheetLook.railEntryAccessibility(title: Text(verbatim: "Brand"), chosenCount: 2)
        #expect(applied.contains(brand), "the first facet's entry, with its count")
        #expect(applied.contains(ActionBarLook.accessibility), "the bar stays under the panes")
        let stacked = AppliedAccessibilityReading.values(
            in: FilterSheet([Self.brand, Self.rating], selection: .constant(Self.panesChoice()), resultCount: 12) {}
                .frame(width: 400, height: 640)
        )
        #expect(!stacked.contains(RailSplitLook.railAccessibility), "stacked unless the app asks for panes")
    }

    @Test("Two panes show only for two facets or more, where the app asks for them and the text leaves room")
    func showsPanes() {
        #expect(!FilterSheetLook.showsPanes(.panes, facetCount: 1, stacksContent: false), "a rail of one is no help")
        #expect(FilterSheetLook.showsPanes(.panes, facetCount: 2, stacksContent: false))
        #expect(!FilterSheetLook.showsPanes(.stacked, facetCount: 3, stacksContent: false))
        #expect(!FilterSheetLook.showsPanes(.panes, facetCount: 3, stacksContent: true))
        let one = AppliedAccessibilityReading.values(
            in: FilterSheet([Self.brand], selection: .constant(Self.panesChoice()), resultCount: 12) {}
                .filterSheetStyle(.panes)
                .frame(width: 400, height: 640)
        )
        #expect(!one.contains(RailSplitLook.railAccessibility), "one facet shows as itself, with no rail")
    }

    @Test("At accessibility sizes the panes give way to the stacked facets")
    func panesStackAtLargeSizes() {
        let applied = AppliedAccessibilityReading.values(in: Self.panes(textSize: .accessibility3))
        #expect(!applied.contains(RailSplitLook.railAccessibility), "no rail and no strip of tabs")
        #expect(applied.contains(ActionBarLook.accessibility))
    }

    @Test("Opening a facet in the rail shows its options and writes its place, as the rail writes the choice")
    func facetOpened() async throws {
        let log = ComponentLog()
        let drawn = DrawnAccessibility(Self.panes(log: log))
        try drawn.activate { $0 == RailSplitLook.entryAccessibility(index: 1, count: 3, isChosen: false) }
        let own = log.sink.entries.filter { $0.category == FilterSheetEvents.category }.map(Entry.init)
        #expect(own.filter { $0.level == .info } == [Entry(.info, "facetOpened index=1")])
        let rail = log.sink.entries.filter { $0.category == RailSplitEvents.category }.map(Entry.init)
        #expect(rail == [Entry(.info, "chosen index=1")])
        // The rail shows the opened facet once the sheet draws again.
        let opened = RailSplitLook.entryAccessibility(index: 1, count: 3, isChosen: true)
        for _ in 0..<20 where !drawn.applied.contains(opened) {
            await Task.yield()
            drawn.redraw()
        }
        #expect(drawn.applied.contains(opened))
        let rating = FilterSheetLook.railEntryAccessibility(title: Text(verbatim: "Rating"), chosenCount: 1)
        #expect(drawn.applied.contains(rating))
    }

    @Test(
        "In two panes it draws in each direction, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func panesDirections(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expectDraws(
            FilterSheet([Self.brand, Self.rating], selection: .constant(Self.panesChoice()), resultCount: 0) {}
                .filterSheetStyle(.panes)
                .padding(20),
            width: 440,
            height: 680,
            family: family,
            direction: direction
        )
    }

    @Test(
        "In two panes, or stacked at the largest text sizes, it stays inside a narrow screen",
        arguments: ScriptRenderingTests.textSizes
    )
    func panesLargest(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            FilterSheet([Self.brand], selection: .constant(Self.panesChoice()), resultCount: 12) {}
                .filterSheetStyle(.panes)
                .frame(height: 900),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }
}
