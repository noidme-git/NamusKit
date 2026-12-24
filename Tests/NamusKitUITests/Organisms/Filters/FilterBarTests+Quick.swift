import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A filter bar's quick chips: one for each facet the app names, before the tokens, showing its choice and opening
/// its facet; and the tokens of a range or a rating, titled by their value.
extension FilterBarTests {
    /// What VoiceOver hears of the X that removes a filter `name`.
    static func removeButton(named name: String) -> ViewAccessibility {
        IconButton(
            title: FilterTokenLook.removeName(Text(verbatim: name)),
            otherNames: [FilterTokenLook.otherRemoveName(Text(verbatim: name))],
            systemImage: FilterTokenLook.removeSymbol,
            style: .borderless,
            role: nil
        ) {}.accessibility
    }

    @Test("A quick chip for each facet the app names, in its order: one the bar doesn't offer is skipped, once each")
    func quickChips() {
        let chips = FilterBarLook.quickChips(
            Self.selection,
            facets: Self.facets,
            quickFacets: ["delivery", "price", "none", "price"]
        )
        #expect(chips.map(\.id) == ["delivery", "price"])
        #expect(chips.map(\.isChosen) == [true, true])
        #expect(chips[1].words == FacetChoiceWords(.range(500...2_000), in: Self.price))
        #expect(FilterBarLook.quickChips(FilterSelection(), facets: Self.facets, quickFacets: ["colour"])
            .map(\.isChosen) == [false])
    }

    @Test("A quick facet's choice shows on its chip, so it gets no token as well")
    func quickFacetsSkipTokens() {
        let tokens = FilterBarLook.tokens(Self.selection, facets: Self.facets, skipping: ["colour"])
        #expect(tokens.map(\.facetID) == ["price", "delivery"])
    }

    /// A price range's token read "Price" whatever the range: people couldn't tell two prices apart on the bar.
    @Test("A range's and a rating's token is titled by its value; its X keeps the facet's name, read after it")
    func valueTitledTokens() throws {
        var selection = Self.selection
        let rating = FilterFacet(id: "rating", title: Text(verbatim: "Rating"), kind: .minimumRating())
        selection.set(.minimumRating(4), for: rating)
        let tokens = FilterBarLook.tokens(selection, facets: Self.facets + [rating])
        let price = try #require(tokens.first { $0.facetID == "price" })
        let range = try #require(FacetChoiceWords(.range(500...2_000), in: Self.price))
        #expect(price.title == range.shown, "the range, not \"Price\"")
        #expect(price.name == Text(verbatim: "Price"))
        #expect(price.reading == range.reading(after: Text(verbatim: "Price")))
        let stars = try #require(tokens.first { $0.facetID == "rating" })
        #expect(stars.title == Text(FacetSectionLook.andUpWords(4)))
        #expect(stars.name == Text(verbatim: "Rating"))
        let red = try #require(tokens.first { $0.optionID == "red" })
        #expect(red.title == Text(verbatim: "Red") && red.name == Text(verbatim: "Red") && red.reading == nil)
        let delivery = try #require(tokens.first { $0.facetID == "delivery" })
        #expect(delivery.title == Text(verbatim: "Pay on delivery") && delivery.reading == nil, "a switch as before")
    }

    /// A rating's chip and token said "4 and up" with nothing to say it was stars (owner item 39).
    @Test("A rating's quick chip and token lead its value with a star, and read as before: the star is decoration")
    func ratingStar() throws {
        let rating = FilterFacet(id: "rating", title: Text(verbatim: "Rating"), kind: .minimumRating())
        var selection = Self.selection
        selection.set(.minimumRating(4), for: rating)
        let facets = Self.facets + [rating]
        let chip = try #require(FilterBarLook.quickChips(selection, facets: facets, quickFacets: ["rating"]).first)
        #expect(chip.words?.symbol == "star.fill")
        #expect(FilterBarLook.quickChipAccessibility(chip).value?.english == "4 and up")
        let tokens = FilterBarLook.tokens(selection, facets: facets)
        #expect(try #require(tokens.first { $0.facetID == "rating" }).symbol == "star.fill")
        #expect(tokens.filter { $0.facetID != "rating" }.allSatisfy { $0.symbol == nil }, "only a rating's")
        let bar = { (quick: [FilterFacet.ID]) in
            AppliedAccessibilityReading.values(in: FilterBar(
                selection: .constant(selection),
                facets: facets,
                quickFacets: quick,
                onShowFilters: {},
                onShowFacet: { _ in }
            )
            .frame(width: 600))
        }
        let unstarred = FilterBar(selection: .constant(Self.selection), facets: Self.facets) {}
        let plain = AppliedAccessibilityReading.values(in: unstarred.frame(width: 600))
        let starredToken = bar([])
        let starredChip = bar(["rating"])
        let hidden = { (applied: [ViewAccessibility]) in applied.filter { $0 == .hidden }.count }
        #expect(hidden(starredToken) > hidden(plain), "the token's star, drawn and hidden from VoiceOver")
        #expect(hidden(starredChip) > hidden(plain), "the chip's star, drawn and hidden from VoiceOver")
        #expect(starredChip.contains(FilterBarLook.quickChipAccessibility(chip)))
    }

    @Test("A quick chip reads its facet, then its choice, selected while chosen; activating it opens the facet")
    func quickChipReading() throws {
        let chips = FilterBarLook.quickChips(
            Self.selection,
            facets: Self.facets,
            quickFacets: ["colour", "delivery"]
        )
        let chosen = FilterBarLook.quickChipAccessibility(chips[0])
        #expect(chosen.label == .words(.given(Text(verbatim: "Colour"))))
        #expect(chosen.value == chips[0].words?.spoken)
        #expect(chosen.traits == .isSelected)
        #expect(chosen.activation == ViewAccessibility.ActionValue(FilterBarQuickAction.open))
        #expect(chosen.inputLabels == [.given(Text(verbatim: "Colour"))])
        let toggle = FilterBarLook.quickChipAccessibility(chips[1])
        #expect(toggle.value == nil, "a switch turned on says so by its selected trait")
        #expect(toggle.traits == .isSelected)
        let unfiltered = FilterBarLook.quickChips(FilterSelection(), facets: Self.facets, quickFacets: ["colour"])
        let open = FilterBarLook.quickChipAccessibility(unfiltered[0])
        #expect(open.value == nil && open.traits == [])
    }

    @Test("Opening a quick facet passes it to the app and is written at info by its place, never the facet")
    func showFacet() {
        let log = ComponentLog()
        var opened: [FilterFacet] = []
        FilterBarLook.showFacet(Self.price, at: 1, events: FilterBarEvents(log: log.log)) { opened.append($0) }
        #expect(opened == [Self.price])
        #expect(log.written == [Written(.info, "quickFacetOpened index=1")])
        #expect(log.sink.entries.allSatisfy { !$0.message.contains("price") })
    }

    @Test("Drawn with a quick facet, the bar reads its chip, and no remove button for its choice")
    func drawnQuickChip() throws {
        let bar = FilterBar(
            selection: .constant(Self.selection),
            facets: Self.facets,
            quickFacets: ["colour"],
            onShowFilters: {},
            onShowFacet: { _ in }
        )
        let applied = AppliedAccessibilityReading.values(in: bar.frame(width: 400))
        let chips = FilterBarLook.quickChips(Self.selection, facets: Self.facets, quickFacets: ["colour"])
        #expect(applied.contains(FilterBarLook.quickChipAccessibility(chips[0])))
        #expect(!applied.contains(Self.removeButton(named: "Red")), "its choice is on the chip")
        #expect(applied.contains(Self.removeButton(named: "Price")), "the price token's X, named by its facet")
        #expect(applied.contains(FilterBarLook.filtersAccessibility(applied: 3)), "the badge counts every facet")
    }

    @Test(
        "Quick chips come first, then the tokens, from the leading edge, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func quickChipsLead(family: Theme.Family, direction: LayoutDirection) throws {
        let quick = FilterFacet(id: "quick", title: Text(verbatim: "Quick"), kind: .options([
            FilterFacet.Option(id: "first", title: ComponentDirection.probe(ComponentDirection.red))
        ], allowsMultiple: true))
        let other = FilterFacet(id: "other", title: Text(verbatim: "Other"), kind: .options([
            FilterFacet.Option(id: "second", title: ComponentDirection.probe(ComponentDirection.blue))
        ], allowsMultiple: true))
        var selection = FilterSelection()
        selection.set(.options(["first"]), for: quick)
        selection.set(.options(["second"]), for: other)
        let bar = FilterBar(
            selection: .constant(selection),
            facets: [quick, other],
            quickFacets: ["quick"],
            onShowFilters: {},
            onShowFacet: { _ in }
        )
        .frame(width: 400)
        try ComponentDirection.expect(
            ComponentDirection.red,
            before: ComponentDirection.blue,
            in: bar,
            family: family,
            direction: direction
        )
    }
}
