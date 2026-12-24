import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct FilterSheetTests {
    static let verified = FilterFacet(id: "verified", title: Text(verbatim: "Verified only"), kind: .toggle)
    static let rating = FilterFacet(id: "rating", title: Text(verbatim: "Rating"), kind: .minimumRating())
    static let facets = [verified, rating]
    private typealias Look = FilterSheetLook
    private typealias Written = LogCoverageTests.Written

    static func chosen() -> FilterSelection {
        var selection = FilterSelection()
        selection.set(.toggledOn, for: verified)
        selection.set(.minimumRating(4), for: rating)
        return selection
    }

    @Test("The main button says how many results the choice shows, in the plural that fits; while counting, no number")
    func showTitle() {
        #expect(String(localized: Look.showTitle(resultCount: nil)) == "Show Results")
        #expect(String(localized: Look.showTitle(resultCount: 1)) == "Show 1 Result")
        #expect(String(localized: Look.showTitle(resultCount: 128)) == "Show 128 Results")
        #expect(String(localized: Look.showTitle(resultCount: 0)) == "Show 0 Results")
    }

    @Test("A choice that shows nothing can't be applied; one still counting can")
    func canApply() {
        #expect(!Look.canApply(resultCount: 0))
        #expect(Look.canApply(resultCount: nil))
        #expect(Look.canApply(resultCount: 3))
    }

    @Test("Applying writes how many facets are chosen, then runs the app's; Clear All empties the choice and says so")
    func applyAndClear() {
        let log = ComponentLog()
        let events = FilterSheetEvents(log: log.log)
        var selection = Self.chosen()
        var applied = 0
        Look.apply(selection, events: events) { applied += 1 }
        #expect(applied == 1)
        Look.clearAll(&selection, facets: Self.facets, events: events)
        #expect(selection.isEmpty)
        #expect(log.written == [Written(.info, "applied facets=2"), Written(.info, "clearedAll")])
    }

    /// A sheet given one facet, as a quick chip opens, emptied the whole draft: every facet the list had, unseen.
    @Test("Clear All clears only the sheet's own facets, and is offered only while one of them has a choice")
    func clearOnlyItsFacets() {
        let log = ComponentLog()
        let colour = FilterFacet(id: "colour", title: Text(verbatim: "Colour"), kind: .options([
            FilterFacet.Option(id: "red", title: Text(verbatim: "Red"))
        ], allowsMultiple: true))
        var selection = Self.chosen()
        selection.set(.options(["red"]), for: colour)
        #expect(Look.canClear(selection, facets: [Self.rating]))
        Look.clearAll(&selection, facets: [Self.rating], events: FilterSheetEvents(log: log.log))
        #expect(selection.choice(for: Self.rating) == nil)
        #expect(selection.choice(for: Self.verified) == .toggledOn, "the switch the sheet doesn't show stays")
        #expect(selection.choice(for: colour) == .options(["red"]), "and so does a facet of the list's")
        #expect(!Look.canClear(selection, facets: [Self.rating]))
        #expect(Look.canClear(selection, facets: Self.facets))
        #expect(log.written == [Written(.info, "clearedAll")])
    }

    @Test("A new count is written at debug; none found is written as a warning too; still counting, nothing")
    func counts() {
        let log = ComponentLog()
        let events = FilterSheetEvents(log: log.log)
        Look.countChanged(to: 12, events: events)
        Look.countChanged(to: nil, events: events)
        Look.countChanged(to: 0, events: events)
        #expect(log.written == [
            Written(.debug, "resultCount count=12"),
            Written(.debug, "resultCount count=0"),
            Written(.warning, "zeroResults")
        ])
    }

    /// A sheet opened on a choice that finds nothing wrote no count, and no warning, until the count changed.
    @Test("The count it opens with is written too, with the warning where it finds nothing")
    func openingCount() {
        let log = ComponentLog()
        let sheet = FilterSheet(Self.facets, selection: .constant(Self.chosen()), resultCount: 0) {}
        _ = Stage(sheet.frame(width: 360, height: 640).log(log.log))
        let written = log.sink.entries.filter { $0.category == FilterSheetEvents.category }.map(Written.init)
        #expect(written.filter { $0.level != .notice } == [
            Written(.debug, "resultCount count=0"),
            Written(.warning, "zeroResults")
        ])
    }

    @Test("Its showing is written at notice, with how many facets it offers")
    func showing() {
        let log = ComponentLog()
        let events = FilterSheetEvents(log: log.log)
        events.appeared(2)
        events.changed(3)
        events.disappeared()
        #expect(log.written == [
            Written(.notice, "appeared facets=2"),
            Written(.notice, "changed facets=3"),
            Written(.notice, "disappeared")
        ])
    }

    @Test("VoiceOver reads its title, each facet's heading, then the bar: Clear All and the button with the count")
    func accessibility() {
        let sheet = FilterSheet(Self.facets, selection: .constant(Self.chosen()), resultCount: 3) {}
        let applied = AppliedAccessibilityReading.values(in: sheet.frame(width: 360, height: 640))
        // The title is the navigation bar's, which the system reads as the screen's heading.
        #expect(String(localized: KitWords.filters) == "Filters")
        #expect(applied.contains(SectionHeaderLook.titleAccessibility), "the rating facet's title, as a heading")
        #expect(applied.contains(ActionBarLook.accessibility), "the bar's group, with its two buttons")
        // The main button is read by its words, the count among them (``showTitle()``), drawn in the script's digits
        // (``countDigits(sample:textSize:)``).
    }

    @Test(
        "The main button's count shows in each script's own digits, inside a narrow phone's sheet, at both sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func countDigits(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        // A switch alone, which draws no digits of its own: the count's are the sheet's only ones.
        let sheet = FilterSheet([Self.verified], selection: .constant(FilterSelection()), resultCount: 128) {}
        try ComponentScripts.expectNativeDigits(
            sheet.frame(height: 640),
            sample: sample,
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test(
        "It draws in each direction, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        // Room around it for an elevated theme's shadow under its bar.
        try ComponentDirection.expectDraws(
            FilterSheet(Self.facets, selection: .constant(Self.chosen()), resultCount: 0) {}.padding(20),
            width: 400,
            height: 680,
            family: family,
            direction: direction
        )
    }

    @Test("Its padding and the space between its facets come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = FilterSheetMetrics(FilterSheetTokens(), in: theme)
        #expect(standard.padding == theme.spacing.large)
        #expect(standard.spacing == theme.spacing.large)
        let custom = FilterSheetMetrics(FilterSheetTokens(padding: 20, spacing: 10), in: theme)
        #expect(custom.padding == TokenSafety.length((20 * theme.density.scale).rounded()))
        #expect(custom.spacing == TokenSafety.length((10 * theme.density.scale).rounded()))
    }
}
