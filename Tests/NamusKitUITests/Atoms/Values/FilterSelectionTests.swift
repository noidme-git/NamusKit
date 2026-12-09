import Foundation
import SwiftUI
import Testing
@testable import NamusKitUI

struct FilterSelectionTests {
    /// A colour facet that takes any number of options; olive is disabled.
    private let colour = FilterFacet(id: "colour", title: Text("Colour"), kind: .options([
        .init(id: "navy", title: Text("Navy"), count: 12),
        .init(id: "red", title: Text("Red"), count: 4),
        .init(id: "olive", title: Text("Olive"), count: 0, isEnabled: false)
    ], allowsMultiple: true))

    /// A size facet that takes one option.
    private let size = FilterFacet(id: "size", title: Text("Size"), kind: .options([
        .init(id: "s", title: Text("S")),
        .init(id: "m", title: Text("M")),
        .init(id: "l", title: Text("L"))
    ], allowsMultiple: false))

    private let price = FilterFacet(
        id: "price",
        title: Text("Price"),
        kind: .range(0...2_000, step: 100, format: .currency(code: "INR"))
    )
    private let delivery = FilterFacet(id: "delivery", title: Text("Pay on delivery"), kind: .toggle)
    private let rating = FilterFacet(id: "rating", title: Text("Rating"), kind: .minimumRating(maximum: 5))

    @Test("A new selection has nothing chosen")
    func empty() {
        let selection = FilterSelection()
        #expect(selection.isEmpty)
        #expect(selection.appliedCount == 0)
        #expect(selection.choice(for: colour) == nil)
    }

    @Test("Toggling options in a facet that takes many adds and removes each")
    func toggleMany() {
        var selection = FilterSelection()
        let choseNavy = selection.toggleOption("navy", in: colour)
        let choseRed = selection.toggleOption("red", in: colour)
        #expect(choseNavy && choseRed)
        #expect(selection.choice(for: colour) == .options(["navy", "red"]))
        let unchoseNavy = selection.toggleOption("navy", in: colour)
        #expect(unchoseNavy)
        #expect(selection.choice(for: colour) == .options(["red"]))
    }

    @Test("Unchoosing the last option clears the facet")
    func toggleLastOff() {
        var selection = FilterSelection()
        selection.toggleOption("navy", in: colour)
        selection.toggleOption("navy", in: colour)
        #expect(selection.choice(for: colour) == nil)
        #expect(selection.isEmpty)
    }

    @Test("In a facet that takes one option, choosing another replaces it")
    func toggleOne() {
        var selection = FilterSelection()
        selection.toggleOption("s", in: size)
        selection.toggleOption("l", in: size)
        #expect(selection.choice(for: size) == .options(["l"]))
        selection.toggleOption("l", in: size)
        #expect(selection.choice(for: size) == nil)
    }

    @Test("A disabled option can't be chosen by a toggle, but the app can set it, and a toggle can unchoose it")
    func disabledOption() {
        var selection = FilterSelection()
        let chose = selection.toggleOption("olive", in: colour)
        #expect(!chose)
        #expect(selection.choice(for: colour) == nil)

        selection.set(.options(["olive"]), for: colour)
        #expect(selection.choice(for: colour) == .options(["olive"]))
        let unchose = selection.toggleOption("olive", in: colour)
        #expect(unchose)
        #expect(selection.choice(for: colour) == nil)
    }

    @Test("Toggling an unknown option, or an option in a facet without options, changes nothing")
    func toggleNothing() {
        var selection = FilterSelection()
        selection.toggleOption("navy", in: colour)
        let before = selection
        let changed = [
            selection.toggleOption("teal", in: colour),
            selection.toggleOption("navy", in: price),
            selection.toggleOption("navy", in: delivery)
        ]
        #expect(changed == [false, false, false])
        #expect(selection == before)
    }

    @Test("Setting options keeps only the facet's own")
    func setOptions() {
        var selection = FilterSelection()
        selection.set(.options(["navy", "teal"]), for: colour)
        #expect(selection.choice(for: colour) == .options(["navy"]))
        selection.set(.options(["teal"]), for: colour)
        #expect(selection.choice(for: colour) == nil)
        selection.set(.options([]), for: colour)
        #expect(selection.choice(for: colour) == nil)
    }

    @Test("Setting several options in a facet that takes one keeps the first in the facet's order")
    func setOptionsInSingleChoice() {
        var selection = FilterSelection()
        selection.set(.options(["l", "m"]), for: size)
        #expect(selection.choice(for: size) == .options(["m"]))
    }

    @Test("A range is pulled inside the facet's bounds and onto its steps", arguments: [
        (500...1_500, 500...1_500),
        (-200...800, 0...800),
        (1_000...5_000, 1_000...2_000),
        (3_000...4_000, 2_000...2_000),
        (-50...(-10), 0...0),
        (449...1_551, 400...1_600),
        (451...1_549, 500...1_500)
    ] as [(ClosedRange<Decimal>, ClosedRange<Decimal>)])
    func range(given: ClosedRange<Decimal>, kept: ClosedRange<Decimal>) {
        var selection = FilterSelection()
        selection.set(.range(given), for: price)
        #expect(selection.choice(for: price) == .range(kept))
    }

    @Test("A range covering the whole facet leaves it unfiltered")
    func wholeRange() {
        var selection = FilterSelection()
        selection.set(.range(0...2_000), for: price)
        #expect(selection.choice(for: price) == nil)
        selection.set(.range(-100...9_000), for: price)
        #expect(selection.choice(for: price) == nil)
    }

    @Test("A toggle facet is on or cleared")
    func toggleFacet() {
        var selection = FilterSelection()
        selection.set(.toggledOn, for: delivery)
        #expect(selection.choice(for: delivery) == .toggledOn)
        selection.set(nil, for: delivery)
        #expect(selection.choice(for: delivery) == nil)
    }

    @Test("A least rating is kept on the facet's scale, and none clears it", arguments: [
        (4, 4),
        (1, 1),
        (5, 5),
        (9, 5),
        (0, nil),
        (-2, nil)
    ] as [(Int, Int?)])
    func minimumRating(given: Int, kept: Int?) {
        var selection = FilterSelection()
        selection.set(.minimumRating(given), for: rating)
        #expect(selection.choice(for: rating) == kept.map(FilterSelection.Choice.minimumRating))
    }

    @Test("A choice of another kind than its facet clears the facet")
    func mismatchedKind() {
        var selection = FilterSelection()
        selection.set(.toggledOn, for: delivery)
        selection.set(.range(0...10), for: delivery)
        #expect(selection.choice(for: delivery) == nil)
        selection.set(.toggledOn, for: colour)
        selection.set(.options(["navy"]), for: price)
        selection.set(.minimumRating(3), for: size)
        #expect(selection.isEmpty)
    }

    @Test("The applied count is the number of facets with a choice, and removing all clears every one")
    func appliedCount() {
        var selection = FilterSelection()
        selection.toggleOption("navy", in: colour)
        selection.toggleOption("red", in: colour)
        selection.set(.range(100...900), for: price)
        selection.set(.toggledOn, for: delivery)
        #expect(selection.appliedCount == 3)
        #expect(!selection.isEmpty)
        selection.removeAll()
        #expect(selection.appliedCount == 0)
        #expect(selection.isEmpty)
    }

    @Test("Facets are told apart by their identifiers")
    func facetsByIdentifier() {
        var selection = FilterSelection()
        selection.toggleOption("navy", in: colour)
        let renamed = FilterFacet(id: "colour", title: Text("Colours"), kind: colour.kind)
        #expect(selection.choice(for: renamed) == .options(["navy"]))
    }

    @Test("A fractional step keeps the span exact, even from numbers that passed through a Double")
    func fractionalStep() throws {
        let tenth = try #require(Decimal(string: "0.1"))
        let share = FilterFacet(id: "share", title: Text("Share"), kind: .range(0...1, step: tenth, format: .percent))
        var selection = FilterSelection()
        selection.set(.range(Decimal(0.1 + 0.2)...Decimal(0.69999)), for: share)
        let lower = try #require(Decimal(string: "0.3"))
        let upper = try #require(Decimal(string: "0.7"))
        #expect(selection.choice(for: share) == .range(lower...upper))
    }

    @Test("A range reaches the upper bound even when the steps don't land on it", arguments: [
        (900...1_049, 900...1_050),
        (900...1_001, 900...1_000),
        (1_020...1_050, 1_000...1_050),
        (1_030...1_050, 1_050...1_050)
    ] as [(ClosedRange<Decimal>, ClosedRange<Decimal>)])
    func upperBoundOffTheSteps(given: ClosedRange<Decimal>, kept: ClosedRange<Decimal>) {
        let distance = FilterFacet(id: "distance", title: Text("Distance"), kind: .range(0...1_050, step: 100))
        var selection = FilterSelection()
        selection.set(.range(given), for: distance)
        #expect(selection.choice(for: distance) == .range(kept))
    }

    @Test("Toggling an option drops the options chosen before that the facet no longer has")
    func toggleInChangedFacet() {
        var selection = FilterSelection()
        selection.toggleOption("navy", in: colour)
        let refreshed = FilterFacet(id: "colour", title: Text("Colour"), kind: .options([
            .init(id: "red", title: Text("Red")),
            .init(id: "black", title: Text("Black"))
        ], allowsMultiple: true))
        selection.toggleOption("red", in: refreshed)
        #expect(selection.choice(for: refreshed) == .options(["red"]))
    }

    @Test("Toggling an option in a facet that now takes one option keeps one: the first left in the facet's order")
    func toggleInFacetNowSingleChoice() {
        let sizes = FilterFacet(id: "size", title: Text("Size"), kind: .options([
            .init(id: "s", title: Text("S")),
            .init(id: "m", title: Text("M")),
            .init(id: "l", title: Text("L"))
        ], allowsMultiple: true))
        var selection = FilterSelection()
        selection.toggleOption("s", in: sizes)
        selection.toggleOption("m", in: sizes)
        selection.toggleOption("l", in: sizes)
        #expect(selection.choice(for: sizes) == .options(["s", "m", "l"]))

        let changed = selection.toggleOption("s", in: size)
        #expect(changed)
        #expect(selection.choice(for: size) == .options(["m"]))
    }

    @Test("Fitting to new facets drops removed options and facets, and follows new bounds")
    func fitToNewFacets() {
        var selection = FilterSelection()
        selection.toggleOption("navy", in: colour)
        selection.toggleOption("red", in: colour)
        selection.set(.range(100...1_900), for: price)
        selection.set(.toggledOn, for: delivery)
        selection.set(.minimumRating(4), for: rating)

        let colourWithoutNavy = FilterFacet(id: "colour", title: Text("Colour"), kind: .options([
            .init(id: "red", title: Text("Red"))
        ], allowsMultiple: true))
        let cheaper = FilterFacet(id: "price", title: Text("Price"), kind: .range(0...1_000, step: 100))
        let ratingAsToggle = FilterFacet(id: "rating", title: Text("Rated"), kind: .toggle)
        let changed = selection.fit(to: [colourWithoutNavy, cheaper, ratingAsToggle])

        #expect(changed)
        #expect(selection.choice(for: colourWithoutNavy) == .options(["red"]))
        #expect(selection.choice(for: cheaper) == .range(100...1_000))
        #expect(selection.choice(for: delivery) == nil)
        #expect(selection.choice(for: ratingAsToggle) == nil)
        #expect(selection.appliedCount == 2)
    }

    @Test("Fitting to the same facets changes nothing")
    func fitToSameFacets() {
        var selection = FilterSelection()
        selection.toggleOption("navy", in: colour)
        selection.set(.range(100...900), for: price)
        let before = selection
        let changed = selection.fit(to: [colour, size, price, delivery, rating])
        #expect(!changed)
        #expect(selection == before)
    }
}
