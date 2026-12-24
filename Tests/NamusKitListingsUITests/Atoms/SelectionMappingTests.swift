import Foundation
import NamusKitListings
import NamusKitListingsUI
import NamusKitUI
import SwiftUI
import Testing

/// What a person chooses in the filters, and the query: they round-trip, constraints with no facet are kept, a span
/// over the whole facet asks nothing, and a span that reaches an end leaves it open.
@MainActor
struct SelectionMappingTests {
    let kind = FilterFacet(Samples.attribute(Samples.kind), currencyCode: "EUR")
    let frameSize = FilterFacet(Samples.attribute(Samples.frameSize), currencyCode: "EUR")
    let lights = FilterFacet(Samples.attribute(Samples.lights), currencyCode: "EUR")
    let price = FilterFacet.price(Text("Price"), bounds: 0...1_000, step: 10, currencyCode: "EUR")

    var facets: [FilterFacet] {
        [kind, frameSize, lights].compactMap(\.self) + [price]
    }

    @Test("Each kind of choice becomes its constraint, and the price its bounds")
    func applying() throws {
        var selection = FilterSelection()
        let kind = try #require(kind)
        let frameSize = try #require(frameSize)
        let lights = try #require(lights)
        selection.set(.options(["road", "electric"]), for: kind)
        selection.set(.range(50...60), for: frameSize)
        selection.set(.toggledOn, for: lights)
        selection.set(.range(100...400), for: price)

        let query = ListingQuery(text: "bike").applying(selection, from: facets)
        #expect(query.text == "bike")
        #expect(query.constraints == [
            Samples.kind: .anyOf(["road", "electric"]),
            Samples.frameSize: .between(.init(lower: 50, upper: 60)),
            Samples.lights: .isOn
        ])
        #expect(query.price == ListingQuery.Bounds(lower: 100, upper: 400))
    }

    @Test("A span reaching the facet's lower end leaves the lower bound open, and its upper end the upper")
    func openEnds() throws {
        let frameSize = try #require(frameSize)
        var selection = FilterSelection()
        selection.set(.range(40...60), for: frameSize)
        selection.set(.range(300...1_000), for: price)
        let query = ListingQuery().applying(selection, from: facets)
        #expect(query.constraints[Samples.frameSize] == .between(.init(upper: 60)))
        #expect(query.price == ListingQuery.Bounds(lower: 300))
    }

    @Test("Nothing chosen asks nothing, and a constraint on an attribute with no facet is kept")
    func keptAndCleared() {
        let query = ListingQuery(
            constraints: [Samples.kind: .anyOf(["road"]), Samples.colours: .anyOf(["red"])],
            price: .init(upper: 500)
        )
        let applied = query.applying(FilterSelection(), from: facets)
        #expect(applied.constraints == [Samples.colours: .anyOf(["red"])])
        #expect(applied.price == nil)
    }

    @Test("A query's constraints and price are chosen in the facets, and round-trip")
    func selectionFromQuery() throws {
        let kind = try #require(kind)
        let frameSize = try #require(frameSize)
        let lights = try #require(lights)
        let query = ListingQuery(
            constraints: [
                Samples.kind: .anyOf(["mountain"]),
                Samples.frameSize: .between(.init(lower: 52)),
                Samples.lights: .isOn
            ],
            price: .init(upper: 250)
        )
        let selection = FilterSelection(query, facets: facets)
        #expect(selection.choice(for: kind) == .options(["mountain"]))
        #expect(selection.choice(for: frameSize) == .range(52...70))
        #expect(selection.choice(for: lights) == .toggledOn)
        #expect(selection.choice(for: price) == .range(0...250))
        #expect(ListingQuery().applying(selection, from: facets) == query)
    }

    @Test("What a facet can't show isn't chosen: a constraint of another kind, or an option it doesn't offer")
    func unshowable() throws {
        let kind = try #require(kind)
        let frameSize = try #require(frameSize)
        let query = ListingQuery(constraints: [
            Samples.kind: .anyOf(["tandem"]),
            Samples.frameSize: .isOn
        ])
        let selection = FilterSelection(query, facets: facets)
        #expect(selection.choice(for: kind) == nil)
        #expect(selection.choice(for: frameSize) == nil)
        #expect(selection.isEmpty)
    }
}
