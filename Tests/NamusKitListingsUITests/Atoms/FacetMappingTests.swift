import Foundation
import NamusKitListings
import NamusKitListingsUI
import NamusKitUI
import SwiftUI
import Testing

/// A listing attribute as a filter facet, and its measure as NamusKitUI's one number format: each kind of attribute
/// and use, with counts, groups and formats.
@MainActor
struct FacetMappingTests {
    typealias Option = ListingAttribute.Option

    // MARK: The measure (ruling 5)

    @Test(
        "A measure maps onto one number format, lengths and areas in the backend's unit",
        arguments: [
            (ListingAttribute.Measure.plain, NumberFormat.number),
            (.year, .year),
            (.percent, .percent),
            (.length(.centimeters), .length(.centimeters, usage: .asProvided)),
            (.area(.squareFeet), .area(.squareFeet, usage: .asProvided)),
            (.custom(symbol: "MP"), .unit(symbol: "MP"))
        ]
    )
    func measure(_ measure: ListingAttribute.Measure, _ format: NumberFormat) {
        #expect(NumberFormat(measure) == format)
    }

    // MARK: Choices

    @Test("A choice offers its listed options, any number, with their counts, titled by the backend's words")
    func choice() throws {
        let facet = try #require(FilterFacet(
            Samples.attribute(Samples.kind), counts: ["road": 12, "electric": 3], currencyCode: "EUR"
        ))
        #expect(facet.id == "attribute:kind")
        #expect(facet.title == Text(verbatim: "Kind"))
        guard case .options(let options, let allowsMultiple, let isSearchable) = facet.kind else {
            Issue.record("Not an options facet: \(facet.kind)")
            return
        }
        #expect(options.map(\.id) == ["road", "mountain", "electric"])
        #expect(options.map(\.count) == [12, nil, 3])
        #expect(options.map(\.title) == ["Road", "Mountain", "Electric"].map { Text(verbatim: $0) })
        #expect(allowsMultiple)
        #expect(isSearchable == false)
    }

    @Test("A searchable choice is found by its names and search terms, under its groups and their index titles")
    func searchableChoice() throws {
        let makes = ListingAttribute(
            key: .sample("make"), title: "Make",
            kind: .choice(.init(options: .loaded(dependsOn: []), isSearchable: true))
        )
        let loaded = [
            Option(id: "a1", title: "Alder", searchTerms: ["Aldr"], group: .init(title: "A", indexTitle: "A")),
            Option(id: "b1", title: "Birch", group: .init(title: "B"))
        ]
        #expect(FilterFacet(makes, currencyCode: "EUR") == nil)
        let facet = try #require(FilterFacet(makes, options: loaded, currencyCode: "EUR"))
        guard case .options(let options, _, let isSearchable) = facet.kind else {
            Issue.record("Not an options facet: \(facet.kind)")
            return
        }
        #expect(isSearchable)
        #expect(options.map(\.searchTerms) == [["Alder", "Aldr"], ["Birch"]])
        #expect(options.map(\.group) == [
            FilterFacet.OptionGroup(Text(verbatim: "A"), indexTitle: Text(verbatim: "A")),
            FilterFacet.OptionGroup(Text(verbatim: "B"))
        ])
    }

    // MARK: Ranges

    @Test("A number is a range over the results' span, an open end the attribute's, in its steps and its measure")
    func number() throws {
        let facet = try #require(FilterFacet(
            Samples.attribute(Samples.frameSize), bounds: .init(lower: 48), currencyCode: "EUR"
        ))
        #expect(facet.kind == .range(48...70, step: 1, format: .length(.centimeters, usage: .asProvided)))
        let year = try #require(FilterFacet(Samples.attribute(Samples.year), currencyCode: "EUR"))
        #expect(year.kind == .range(1990...2030, step: 1, format: .year))
    }

    @Test("Money is a range in the app's currency")
    func money() throws {
        let facet = try #require(FilterFacet(
            Samples.attribute(Samples.deposit), bounds: .init(upper: 300), currencyCode: "EUR"
        ))
        #expect(facet.kind == .range(0...300, format: .currency(code: "EUR")))
    }

    @Test("A range with an end unknown, or no span between its ends, has no facet")
    func rangeWithoutSpan() {
        let open = ListingAttribute(
            key: .sample("open"), title: "Open", kind: .number(bounds: nil, step: nil, measure: .plain)
        )
        #expect(FilterFacet(open, currencyCode: "EUR") == nil)
        #expect(FilterFacet(open, bounds: .init(lower: 1, upper: 9), currencyCode: "EUR")?.kind == .range(1...9))
        #expect(FilterFacet(open, bounds: .init(lower: 5, upper: 5), currencyCode: "EUR") == nil)
    }

    @Test("The price facet is a range in its currency, under the price's identifier")
    func price() {
        let facet = FilterFacet.price(Text("Price"), bounds: 10...900, step: 10, currencyCode: "EUR")
        #expect(facet.id == "price")
        #expect(facet.kind == .range(10...900, step: 10, format: .currency(code: "EUR")))
    }

    // MARK: Other kinds and uses

    @Test("A flag is a toggle")
    func flag() {
        #expect(FilterFacet(Samples.attribute(Samples.lights), currencyCode: "EUR")?.kind == .toggle)
    }

    @Test("Text, dates and attributes not offered as filters have no facet; a quick filter has one")
    func noFacet() {
        #expect(FilterFacet(Samples.attribute(Samples.serial), currencyCode: "EUR") == nil)
        #expect(FilterFacet(Samples.attribute(Samples.available), currencyCode: "EUR") == nil)
        #expect(FilterFacet(Samples.attribute(Samples.sensor), currencyCode: "EUR") == nil)
        var quick = Samples.attribute(Samples.lights)
        quick.uses = [.quickFilter]
        #expect(FilterFacet(quick, currencyCode: "EUR")?.kind == .toggle)
    }
}
