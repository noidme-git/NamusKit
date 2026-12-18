import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct FilterBarTests {
    static let colour = FilterFacet(id: "colour", title: Text(verbatim: "Colour"), kind: .options([
        FilterFacet.Option(id: "red", title: Text(verbatim: "Red")),
        FilterFacet.Option(id: "blue", title: Text(verbatim: "Blue")),
        FilterFacet.Option(id: "green", title: Text(verbatim: "Green"))
    ], allowsMultiple: true))
    static let price = FilterFacet(id: "price", title: Text(verbatim: "Price"), kind: .range(0...5_000, step: 100))
    static let delivery = FilterFacet(id: "delivery", title: Text(verbatim: "Pay on delivery"), kind: .toggle)
    static let facets = [colour, price, delivery]

    static var selection: FilterSelection {
        var selection = FilterSelection()
        selection.set(.options(["blue", "red"]), for: colour)
        selection.set(.range(500...2_000), for: price)
        selection.set(.toggledOn, for: delivery)
        return selection
    }

    @Test("A token for each option chosen, in the facet's order, and one for each other facet with a choice")
    func tokens() {
        let tokens = FilterBarLook.tokens(Self.selection, facets: Self.facets)
        #expect(tokens.map(\.facetID) == ["colour", "colour", "price", "delivery"])
        #expect(tokens.map(\.optionID) == ["red", "blue", nil, nil])
        #expect(FilterBarLook.tokens(FilterSelection(), facets: Self.facets).isEmpty)
    }

    @Test("The tokens follow the order of the facets, whatever kind each facet is")
    func tokenOrder() {
        let tokens = FilterBarLook.tokens(Self.selection, facets: [Self.price, Self.colour, Self.delivery])
        #expect(tokens.map(\.facetID) == ["price", "colour", "colour", "delivery"])
        #expect(tokens.map(\.optionID) == [nil, "red", "blue", nil])
    }

    @Test("Each token has its own identity, even where facet and option identifiers joined by a dot would match")
    func distinctTokens() {
        func options(_ id: String, _ optionIDs: String...) -> FilterFacet {
            let options = optionIDs.map { FilterFacet.Option(id: $0, title: Text(verbatim: $0)) }
            return FilterFacet(id: id, title: Text(verbatim: id), kind: .options(options, allowsMultiple: true))
        }
        let facets = [
            options("size", "eu.42"),
            options("size.eu", "42"),
            options("brand", "nike"),
            FilterFacet(id: "brand.nike", title: Text(verbatim: "Nike only"), kind: .toggle)
        ]
        var selection = FilterSelection()
        selection.set(.options(["eu.42"]), for: facets[0])
        selection.set(.options(["42"]), for: facets[1])
        selection.set(.options(["nike"]), for: facets[2])
        selection.set(.toggledOn, for: facets[3])
        let tokens = FilterBarLook.tokens(selection, facets: facets)
        #expect(tokens.count == 4)
        #expect(Set(tokens.map(\.id)).count == tokens.count, "no two tokens share an identity")
    }

    @Test("Removing a token clears its option or its facet, written at info by its position; never a facet or title")
    func remove() {
        let log = ComponentLog()
        let events = FilterBarEvents(log: log.log)
        let selection = HeldValue(Self.selection)
        let tokens = FilterBarLook.tokens(selection.value, facets: Self.facets)
        FilterBarLook.remove(tokens[0], at: 0, from: selection.binding, facets: Self.facets, events: events)
        #expect(selection.value.choice(for: Self.colour) == .options(["blue"]))
        FilterBarLook.remove(tokens[2], at: 2, from: selection.binding, facets: Self.facets, events: events)
        #expect(selection.value.choice(for: Self.price) == nil)
        #expect(selection.value.appliedCount == 2)
        #expect(log.written == [
            LogCoverageTests.Written(.info, "tokenRemoved index=0"),
            LogCoverageTests.Written(.info, "tokenRemoved index=2")
        ])
    }

    @Test("Clear all clears every facet, and the filters button runs the app's action; each written at info")
    func clearAndOpen() {
        let log = ComponentLog()
        let events = FilterBarEvents(log: log.log)
        let selection = HeldValue(Self.selection)
        FilterBarLook.clearAll(selection.binding, events: events)
        #expect(selection.value.isEmpty)
        var opened = false
        FilterBarLook.showFilters(events: events) { opened = true }
        #expect(opened)
        #expect(log.written == [
            LogCoverageTests.Written(.info, "clearedAll count=3"),
            LogCoverageTests.Written(.info, "filtersOpened")
        ])
    }

    @Test("How many filters apply is written at debug as the bar shows and as it changes")
    func appliedCount() {
        let log = ComponentLog()
        func bar(_ selection: FilterSelection) -> some View {
            FilterBar(selection: .constant(selection), facets: Self.facets) {}.log(log.log)
        }
        let stage = Stage(bar(Self.selection))
        stage.show(bar(FilterSelection()))
        let written = log.written.filter { $0.message.hasPrefix("appliedCount") }
        #expect(written == [
            LogCoverageTests.Written(.debug, "appliedCount count=3"),
            LogCoverageTests.Written(.debug, "appliedCount count=0")
        ])
    }

    @Test("VoiceOver hears the filters button with how many apply, each token's remove button, and Clear all")
    func words() {
        #expect(String(localized: FilterBarLook.filtersWords) == "Filters")
        #expect(String(localized: KitWords.clearAll) == "Clear all")
        #expect(AccessibilityWords(FilterBarLook.filtersAccessibility(applied: 3)).value == "3 applied")
        #expect(FilterBarLook.filtersAccessibility(applied: 0).value == nil, "nothing applied says nothing")
        let applied = AppliedAccessibilityReading.values(
            in: FilterBar(selection: .constant(Self.selection), facets: Self.facets) {}
        )
        #expect(applied.contains(FilterBarLook.filtersAccessibility(applied: 3)))
        let removeRed = IconButton(
            title: FilterTokenLook.removeName(Text(verbatim: "Red")),
            otherNames: [FilterTokenLook.otherRemoveName(Text(verbatim: "Red"))],
            systemImage: FilterTokenLook.removeSymbol,
            style: .borderless,
            role: nil
        ) {}.accessibility
        #expect(applied.contains(removeRed), "each token's remove button")
        let empty = AppliedAccessibilityReading.values(
            in: FilterBar(selection: .constant(FilterSelection()), facets: Self.facets) {}
        )
        #expect(empty.contains(FilterBarLook.filtersAccessibility(applied: 0)))
    }

    @Test(
        "How many apply, for one and for five, reads in each language",
        .enabled(if: BuiltStrings.areChecked, "Only builds that compile String Catalogs ship translations"),
        arguments: [
            PluralWordsTests.Reading(language: "en", one: "1 applied", five: "5 applied"),
            PluralWordsTests.Reading(language: "hi", one: "1 लागू", five: "5 लागू"),
            PluralWordsTests.Reading(language: "ta", one: "1 பயன்படுத்தப்பட்டது", five: "5 பயன்படுத்தப்பட்டன"),
            PluralWordsTests.Reading(language: "te", one: "1 వర్తించబడింది", five: "5 వర్తించబడ్డాయి")
        ]
    )
    func appliedPlurals(reading: PluralWordsTests.Reading) throws {
        let locale = try #require(BuiltStrings.languages[reading.language])
        #expect(BuiltStrings.string(FilterBarLook.appliedWords(1), in: locale) == reading.one)
        #expect(BuiltStrings.string(FilterBarLook.appliedWords(5), in: locale) == reading.five)
    }

    @Test(
        "The tokens run from the leading edge, the first before the second, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let facet = FilterFacet(id: "colour", title: Text(verbatim: "Colour"), kind: .options([
            FilterFacet.Option(id: "first", title: ComponentDirection.probe(ComponentDirection.red)),
            FilterFacet.Option(id: "second", title: ComponentDirection.probe(ComponentDirection.blue))
        ], allowsMultiple: true))
        var selection = FilterSelection()
        selection.set(.options(["first", "second"]), for: facet)
        let bar = FilterBar(selection: .constant(selection), facets: [facet]) {}
            .frame(width: 360)
        try ComponentDirection.expect(
            ComponentDirection.red,
            before: ComponentDirection.blue,
            in: bar,
            family: family,
            direction: direction
        )
    }

    @Test(
        "The sort menu sits beside the tokens, and at the accessibility sizes under them, so they keep the bar's width",
        arguments: [DynamicTypeSize.large, .accessibility5]
    )
    func sortMenuAtLargestSizes(textSize: DynamicTypeSize) throws {
        let facet = FilterFacet(id: "colour", title: Text(verbatim: "Colour"), kind: .options([
            FilterFacet.Option(id: "red", title: ComponentDirection.probe(ComponentDirection.red))
        ], allowsMultiple: true))
        var selection = FilterSelection()
        selection.set(.options(["red"]), for: facet)
        let bar = FilterBar(selection: .constant(selection), facets: [facet]) {} sort: {
            SortMenuLabel(chosen: ComponentDirection.probe(ComponentDirection.blue))
        }
        .frame(width: ComponentScripts.narrowWidth)
        .environment(\.dynamicTypeSize, textSize)
        let pixels = try ComponentDirection.draw(bar, in: .solid, direction: .leftToRight)
        let token = pixels.rows(showing: ComponentDirection.red)
        let sort = pixels.rows(showing: ComponentDirection.blue)
        let tokenRows = try #require(token.first, "the token draws")...(token.last ?? 0)
        let sortRows = try #require(sort.first, "the sort menu draws")...(sort.last ?? 0)
        if textSize.isAccessibilitySize {
            #expect(sortRows.lowerBound > tokenRows.upperBound, "under the tokens: \(tokenRows), \(sortRows)")
        } else {
            #expect(tokenRows.overlaps(sortRows), "on the tokens' line: \(tokenRows), \(sortRows)")
        }
    }

    @Test(
        "A token in each script shows whole inside the bar, and the count in the script's digits",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let facet = FilterFacet(id: "colour", title: Text(verbatim: "Colour"), kind: .options([
            FilterFacet.Option(id: "one", title: Text(verbatim: sample.label))
        ], allowsMultiple: true))
        var selection = FilterSelection()
        selection.set(.options(["one"]), for: facet)
        try ComponentScripts.expectNativeDigits(
            FilterBar(selection: .constant(selection), facets: [facet]) {},
            sample: sample,
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test("Its spacing and padding come from its tokens, over the theme's")
    func metrics() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = FilterBarMetrics(FilterBarTokens(), in: theme)
        #expect(standard.spacing == theme.spacing.small)
        #expect(standard.padding == theme.spacing.small)
        let custom = FilterBarMetrics(FilterBarTokens(spacing: 4, padding: 10), in: theme)
        #expect(custom.spacing == TokenSafety.length((4 * theme.density.scale).rounded()))
        #expect(custom.padding == TokenSafety.length((10 * theme.density.scale).rounded()))
    }
}
