import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A product's page: choosing its variants, its size chart, checking delivery to a postal code, its price as Indian
/// listings must show it, its reviews, what it writes, and its drawing in both directions.
@MainActor
struct ProductDetailPageTests {
    @Test("Adding to the cart before a size and a colour are chosen shows which are missing, and adds nothing")
    func missingChoices() {
        var choices = ProductDetailChoices(.variants)
        #expect(choices.missing == ["size", "colour"])
        choices.add()
        #expect(choices.showsMissing)
        #expect(!choices.isInCart)
        choices.variants = ["size": "m", "colour": "indigo"]
        #expect(choices.missing.isEmpty)
        choices.add()
        #expect(choices.isInCart)
        #expect(!choices.canAdd, "what's in the cart isn't added twice")
    }

    @Test("A size that's sold out can't be added, and says so")
    func unavailableSize() {
        var choices = ProductDetailChoices(.unavailableSize)
        #expect(choices.chosenStock == .outOfStock)
        #expect(!choices.canAdd)
        choices.add()
        #expect(!choices.isInCart)
        choices.variants["size"] = "l"
        #expect(choices.canAdd)
    }

    @Test("A postal code is six digits, the first not a zero")
    func postalCodes() {
        #expect(SampleShop.isPostalCode("560034"))
        #expect(!SampleShop.isPostalCode("56003"))
        #expect(!SampleShop.isPostalCode("060034"))
        #expect(!SampleShop.isPostalCode("56003a"))
    }

    @Test("Checking a postal code shows whether it's delivered to, and when it arrives where it is")
    func delivery() throws {
        var choices = ProductDetailChoices(.variants)
        #expect(choices.estimate == nil)
        choices.check("560034")
        let deliverable = try #require(choices.estimate)
        #expect(deliverable.isDeliverable)
        #expect(deliverable.arrival != nil)
        choices.check("110001")
        #expect(choices.estimate?.isDeliverable == false)
        #expect(ProductDetailChoices(.deliverable).estimate?.isDeliverable == true)
        #expect(ProductDetailChoices(.notDeliverable).estimate?.isDeliverable == false)
    }

    @Test("The price shows below the MRP, which includes taxes, as Indian listings must")
    func price() {
        let product = SampleShop.featured
        #expect(product.mrp > product.price)
        let facts = Set(SampleShop.declarations(of: product).map(\.id))
        #expect(facts == ["mrp", "netQuantity", "unitPrice", "origin", "maker", "customerCare"])
    }

    @Test("The size chart has a row for each size the picker offers, in centimetres and in inches")
    func sizeChartRows() throws {
        let sizes = try #require(SampleShop.variants.first { $0.id == "size" }).options.map(\.id)
        #expect(SampleShop.sizeChartUnits.map(\.id) == ["cm", "in"])
        for unit in SampleShop.SizeChartUnit.allCases {
            let rows = SampleShop.sizeChart(in: unit)
            #expect(rows.map(\.id) == sizes, "\(unit)")
            #expect(rows.allSatisfy { $0.cells.count == SampleShop.sizeChartColumns.count - 1 }, "\(unit)")
        }
    }

    @Test("The size chart highlights the size chosen, sold out or not, and none before one is chosen", arguments: [
        (ProductDetailState.variants, nil),
        (.deliverable, 1),
        (.unavailableSize, 3)
    ] as [(ProductDetailState, Int?)])
    func sizeChartHighlight(state: ProductDetailState, row: Int?) {
        #expect(ProductDetailChoices(state).sizeChartRow == row)
    }

    @Test("The size chart draws inside a phone's screen, left to right and right to left")
    func sizeChartDraws() throws {
        try PageChecks.expectDraws(ProductSizeChart(highlightedRow: 1))
    }

    @Test("Choosing a rating shows only its reviews; a product with none shows none")
    func reviews() {
        var choices = ProductDetailChoices(.variants)
        #expect(choices.shownReviews.count == SampleShop.reviews.count)
        choices.ratingFilter = 5
        #expect(!choices.shownReviews.isEmpty)
        #expect(choices.shownReviews.allSatisfy { $0.rating == 5 })
        let none = ProductDetailChoices(.noReviews)
        #expect(none.shownReviews.isEmpty)
        #expect(none.ratings.isEmpty)
    }

    @Test("A review marked helpful stays marked until it's marked again")
    func helpful() {
        var choices = ProductDetailChoices(.variants)
        let first = SampleShop.reviews[0].id
        choices[isHelpful: first] = true
        #expect(choices[isHelpful: first])
        choices[isHelpful: first] = false
        #expect(!choices[isHelpful: first])
    }

    @Test("Each state is drawn under its template's phase, and nothing written carries the shop's words", arguments: [
        (ProductDetailState.variants, "appeared phase=loaded"),
        (.unavailableSize, "appeared phase=loaded"),
        (.deliverable, "appeared phase=loaded"),
        (.notDeliverable, "appeared phase=loaded"),
        (.noReviews, "appeared phase=loaded"),
        (.loading, "appeared phase=loading")
    ])
    func states(state: ProductDetailState, appeared: String) {
        let entries = PageChecks.entries(of: NavigationStack { ProductDetailPage(state: state) })
        let written = PageChecks.written(entries, in: DetailTemplateEvents.category)
        #expect(written.first == LogCoverageTests.Written(.notice, appeared))
        PageChecks.expectNothingPrivate(in: entries, hiding: PageChecks.shopWords)
    }

    @Test(
        "Each state draws inside a phone's screen, left to right and right to left",
        arguments: ProductDetailState.allCases
    )
    func draws(state: ProductDetailState) throws {
        try PageChecks.expectDraws(ProductDetailPage(state: state))
    }

    @Test("VoiceOver reads the page as its template's container, with its bar of actions")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: ProductDetailPage(state: .variants).frame(width: PageChecks.width, height: PageChecks.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
        #expect(applied.contains(ActionBarLook.accessibility))
    }
}
