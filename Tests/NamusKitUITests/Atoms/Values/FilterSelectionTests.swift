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
        let choseNavy = selection.toggle("navy", in: colour)
        let choseRed = selection.toggle("red", in: colour)
        #expect(choseNavy && choseRed)
        #expect(selection.choice(for: colour) == .options(["navy", "red"]))
        let unchoseNavy = selection.toggle("navy", in: colour)
        #expect(unchoseNavy)
        #expect(selection.choice(for: colour) == .options(["red"]))
    }

    @Test("Unchoosing the last option clears the facet")
    func toggleLastOff() {
        var selection = FilterSelection()
        selection.toggle("navy", in: colour)
        selection.toggle("navy", in: colour)
        #expect(selection.choice(for: colour) == nil)
        #expect(selection.isEmpty)
    }

    @Test("In a facet that takes one option, choosing another replaces it")
    func toggleOne() {
        var selection = FilterSelection()
        selection.toggle("s", in: size)
        selection.toggle("l", in: size)
        #expect(selection.choice(for: size) == .options(["l"]))
        selection.toggle("l", in: size)
        #expect(selection.choice(for: size) == nil)
    }

    @Test("A disabled option can't be chosen, but can be unchosen")
    func disabledOption() {
        var selection = FilterSelection()
        let chose = selection.toggle("olive", in: colour)
        #expect(!chose)
        #expect(selection.choice(for: colour) == nil)

        selection.set(.options(["olive"]), for: colour)
        #expect(selection.choice(for: colour) == .options(["olive"]))
        let unchose = selection.toggle("olive", in: colour)
        #expect(unchose)
        #expect(selection.choice(for: colour) == nil)
    }

    @Test("Toggling an unknown option, or in a facet without options, changes nothing")
    func toggleNothing() {
        var selection = FilterSelection()
        selection.toggle("navy", in: colour)
        let before = selection
        let changed = [
            selection.toggle("teal", in: colour),
            selection.toggle("navy", in: price),
            selection.toggle("navy", in: delivery)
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

    @Test("A range is pulled inside the facet's bounds", arguments: [
        (500.0...1_500.0, 500.0...1_500.0),
        (-200.0...800.0, 0.0...800.0),
        (1_000.0...5_000.0, 1_000.0...2_000.0),
        (3_000.0...4_000.0, 2_000.0...2_000.0),
        (-50.0...(-10.0), 0.0...0.0)
    ])
    func range(given: ClosedRange<Double>, kept: ClosedRange<Double>) {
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
        selection.toggle("navy", in: colour)
        selection.toggle("red", in: colour)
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
        selection.toggle("navy", in: colour)
        let renamed = FilterFacet(id: "colour", title: Text("Colours"), kind: colour.kind)
        #expect(selection.choice(for: renamed) == .options(["navy"]))
    }
}
