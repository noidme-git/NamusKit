import Foundation
import NamusKitListings
import Testing

/// A query in its one form, so two that search for the same listings compare equal however the person typed them.
struct ListingQueryTests {
    static let colour = ListingAttribute.Key.sample("colour")
    static let gears = ListingAttribute.Key.sample("gears")

    @Test("The words are trimmed, their spaces made one, and folded")
    func textIsTrimmedAndFolded() {
        let query = ListingQuery(text: "  Café\t RACER\n bike  ")
        #expect(query.normalized(locale: nil).text == "cafe racer bike")
        #expect(ListingQuery(text: " \n ").normalized(locale: nil).text == "")
    }

    @Test("The words are folded in the locale's language: Turkish lowers an I without its dot")
    func textIsFoldedByLocale() {
        let query = ListingQuery(text: "KIRMIZI")
        #expect(query.normalized(locale: Locale(identifier: "tr_TR")).text == "kırmızı")
        #expect(query.normalized(locale: nil).text == "kirmizi")
    }

    @Test("A constraint that holds every listing is dropped, as is a price open at both ends")
    func emptyConstraintsAreDropped() {
        let query = ListingQuery(
            constraints: [
                Self.colour: .anyOf([]),
                Self.gears: .between(.init()),
                Samples.frameSize: .between(.init(lower: 52))
            ],
            price: .init()
        )
        let normalized = query.normalized(locale: nil)
        #expect(normalized.constraints == [Samples.frameSize: .between(.init(lower: 52))])
        #expect(normalized.price == nil)
    }

    @Test("Everything else is kept as it was")
    func restIsKept() {
        let query = ListingQuery(
            text: "bike",
            categoryID: Samples.bicycles,
            constraints: [Self.colour: .anyOf(["red"]), Self.gears: .isOn],
            price: .init(upper: 600),
            area: .region("region-7"),
            sort: .priceLowToHigh
        )
        #expect(query.normalized(locale: nil) == query)
    }

    @Test("Queries that search for the same listings are equivalent; others aren't")
    func equivalence() {
        let typed = ListingQuery(
            text: " Road  BIKE ",
            categoryID: Samples.bicycles,
            constraints: [Self.colour: .anyOf(["red", "blue"]), Self.gears: .anyOf([])],
            price: .init()
        )
        let tidy = ListingQuery(
            text: "road bike",
            categoryID: Samples.bicycles,
            constraints: [Self.colour: .anyOf(["blue", "red"])]
        )
        #expect(typed.isEquivalent(to: tidy, locale: nil))
        #expect(tidy.isEquivalent(to: typed, locale: nil))
        #expect(typed != tidy)

        var cheaper = tidy
        cheaper.price = .init(upper: 300)
        #expect(cheaper.isEquivalent(to: tidy, locale: nil) == false)
        var sorted = tidy
        sorted.sort = .newest
        #expect(sorted.isEquivalent(to: tidy, locale: nil) == false)
    }
}
