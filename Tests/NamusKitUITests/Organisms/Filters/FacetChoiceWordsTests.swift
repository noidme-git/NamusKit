import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The words a facet's choice reads in outside its facet, on a quick chip or a token: the first option and how many
/// more, a range's two ends, or "4 and up"; and what VoiceOver hears of it.
@MainActor
struct FacetChoiceWordsTests {
    static let colour = FilterFacet(id: "colour", title: Text(verbatim: "Colour"), kind: .options([
        FilterFacet.Option(id: "red", title: Text(verbatim: "Red")),
        FilterFacet.Option(id: "blue", title: Text(verbatim: "Blue")),
        FilterFacet.Option(id: "green", title: Text(verbatim: "Green"))
    ], allowsMultiple: true))
    static let count = FilterFacet(id: "count", title: Text(verbatim: "Count"), kind: .range(0...5_000, step: 100))
    static let price = FilterFacet(
        id: "price",
        title: Text(verbatim: "Price"),
        kind: .range(0...5_000, step: 100, format: .currency(code: "INR"))
    )
    static let year = FilterFacet(id: "year", title: Text(verbatim: "Year"), kind: .range(1990...2026, format: .year))
    static let rating = FilterFacet(id: "rating", title: Text(verbatim: "Rating"), kind: .minimumRating())
    static let delivery = FilterFacet(id: "delivery", title: Text(verbatim: "Pay on delivery"), kind: .toggle)

    @Test("One option reads as itself; several as the first, in the facet's order, and how many more")
    func options() throws {
        let one = try #require(FacetChoiceWords(.options(["blue"]), in: Self.colour))
        #expect(one.shown == Text(verbatim: "Blue"))
        #expect(one.more == 0)
        #expect(one.spoken == .given(Text(verbatim: "Blue")))
        let two = try #require(FacetChoiceWords(.options(["blue", "red"]), in: Self.colour))
        #expect(two.shown == Text(verbatim: "Red"), "first in the facet's order, not the order chosen")
        #expect(two.more == 1)
        #expect(two.spoken == .given(try #require(SpokenList.joined([Text(verbatim: "Red"), Text(KitWords.more(1))]))))
    }

    @Test("A range shows its two ends as its slider writes them, and reads From and To")
    func range() throws {
        let words = try #require(FacetChoiceWords(.range(500...2_000), in: Self.count))
        let style = NumberFormat.Style(.number)
        #expect(words.shown == KitWords.range(Text(500.0, format: style), Text(2_000.0, format: style)))
        #expect(words.more == 0)
        #expect(words.spoken.english == "From 500 to 2,000")
        let price = try #require(FacetChoiceWords(.range(500...2_000), in: Self.price))
        #expect(price.spoken.english == "From 500 Indian rupees to 2,000 Indian rupees")
        let years = try #require(FacetChoiceWords(.range(2015...2024), in: Self.year))
        #expect(years.spoken.english == "From 2015 to 2024", "a year is never grouped")
    }

    @Test("A least rating shows and reads \"4 and up\"")
    func rating() throws {
        let words = try #require(FacetChoiceWords(.minimumRating(4), in: Self.rating))
        #expect(words.shown == Text(FacetSectionLook.andUpWords(4)))
        #expect(words.spoken.english == "4 and up")
    }

    /// "4 and up" alone didn't say what was counted on a bar of chips (owner item 39).
    @Test("A least rating leads with a filled star, which VoiceOver skips; no other kind has a symbol")
    func ratingSymbol() throws {
        #expect(try #require(FacetChoiceWords(.minimumRating(4), in: Self.rating)).symbol == "star.fill")
        #expect(try #require(FacetChoiceWords(.range(500...2_000), in: Self.price)).symbol == nil)
        #expect(try #require(FacetChoiceWords(.options(["red"]), in: Self.colour)).symbol == nil)
    }

    /// A money range showed both amounts in full, "₹1,500 – ₹30,000", wider than a chip should be (owner item 39).
    @Test("A money range shows in the locale's compact form, its symbol once; VoiceOver still reads both in full")
    func compactMoney() throws {
        let price = try #require(FacetChoiceWords(.range(1_500...30_000), in: Self.price))
        #expect(price.shown == NumberFormat.compactRange(1_500, 30_000, currencyCode: "INR"))
        #expect(price.spoken.english == "From 1,500 Indian rupees to 30,000 Indian rupees")
        let count = try #require(FacetChoiceWords(.range(1_500...30_000), in: Self.count))
        let style = NumberFormat.Style(.number)
        let full = KitWords.range(Text(1_500.0, format: style), Text(30_000.0, format: style))
        #expect(count.shown == full, "a range of plain numbers stays in full")
    }

    @Test("A switch, nothing chosen, options no longer offered, or a choice of another kind have no words")
    func noWords() {
        #expect(FacetChoiceWords(.toggledOn, in: Self.delivery) == nil)
        #expect(FacetChoiceWords(nil, in: Self.colour) == nil)
        #expect(FacetChoiceWords(.options(["purple"]), in: Self.colour) == nil)
        #expect(FacetChoiceWords(.minimumRating(4), in: Self.colour) == nil)
    }

    @Test("On a token, the choice reads after its facet's title: Price, then the range")
    func reading() throws {
        let words = try #require(FacetChoiceWords(.range(500...2_000), in: Self.count))
        let spoken = KitWords.spokenRange(
            500.0,
            format: NumberFormat.Style(.number).spoken,
            2_000.0,
            format: NumberFormat.Style(.number).spoken
        )
        let expected = try #require(SpokenList.joined([Text(verbatim: "Count"), Text(spoken)]))
        #expect(words.reading(after: Self.count.title) == .given(expected))
    }
}
