import SwiftUI
import Testing
@testable import NamusKitUI

struct ProductSummaryTests {
    @Test("A product's discount is its price's, from the original price")
    func discount() {
        let product = Self.product(price: 499, originalPrice: 999)
        #expect(product.discountFraction == Decimal(string: "0.5"))
    }

    @Test("A product shows no discount without both prices, or under 1%")
    func noDiscount() {
        #expect(Self.product(price: 499, originalPrice: nil).discountFraction == nil)
        #expect(Self.product(price: nil, originalPrice: 999).discountFraction == nil)
        #expect(Self.product(price: 995, originalPrice: 1_000).discountFraction == nil)
        #expect(Self.product(price: 1_000, originalPrice: 999).discountFraction == nil)
    }

    @Test("A product priced as a range, or per period, shows no discount: there's no one price to measure it to")
    func discountOnlyForOnePricePaidOnce() throws {
        let original = Price(amount: 999, currencyCode: "INR")
        let range = try #require(Pricing(
            price: Price(amount: 499, currencyCode: "INR"),
            highestPrice: Price(amount: 899, currencyCode: "INR")
        ))
        let monthly = Pricing(amount: 499, currencyCode: "INR", period: .month)
        for pricing in [range, monthly] {
            let product = ProductSummary(
                id: "product-1",
                title: Text(verbatim: "Product"),
                price: pricing,
                originalPrice: original,
                isSponsored: false
            )
            #expect(product.discountFraction == nil, "\(pricing)")
            #expect(product.price == pricing, "kept as the app gave it")
        }
    }

    @Test("A product is in stock, with no highlights, swatches or rating, unless the app says otherwise")
    func defaults() {
        let product = Self.product(price: 499, originalPrice: nil)
        #expect(product.stock == .inStock)
        #expect(product.highlights.isEmpty)
        #expect(product.swatches.isEmpty)
        #expect(product.rating == nil)
    }

    @Test("A product has no notes and no delivery unless the app gives them")
    func noNotesOrDelivery() {
        let product = Self.product(price: 499, originalPrice: nil)
        #expect(product.notes.isEmpty)
        #expect(product.delivery == nil)
    }

    @Test("A product keeps the notes the app gives, in their order, and its delivery")
    func notesAndDeliveryKept() {
        let offer = Highlight(Text(verbatim: "10% off with a bank card"), systemImage: "tag", tone: .success)
        let wrapped = Highlight(Text(verbatim: "Gift wrap available"))
        let delivery = DeliveryEstimate(isDeliverable: true, title: Text(verbatim: "Free delivery"))
        let product = ProductSummary(
            id: "product-1",
            title: Text(verbatim: "Product"),
            price: Pricing(amount: 499, currencyCode: "INR"),
            notes: [offer, wrapped],
            delivery: delivery,
            isSponsored: false
        )
        #expect(product.notes == [offer, wrapped])
        #expect(product.delivery == delivery)
    }

    /// A card is drawn again only when its value changes: notes or a delivery that didn't count would leave old ones
    /// showing.
    @Test("Two products that differ only in their notes, or only in their delivery, are different products")
    func notesAndDeliveryCount() {
        var product = Self.product(price: 499, originalPrice: nil)
        let plain = product
        product.notes = [Highlight(Text(verbatim: "Exchange offer"))]
        #expect(product != plain)
        product = plain
        product.delivery = DeliveryEstimate(isDeliverable: false)
        #expect(product != plain)
        product.delivery = DeliveryEstimate(isDeliverable: true)
        #expect(product != plain)
    }

    /// A product in rupees, with whole-rupee prices.
    private static func product(price: Int?, originalPrice: Int?) -> ProductSummary {
        ProductSummary(
            id: "product-1",
            title: Text(verbatim: "Product"),
            price: price.map { Pricing(amount: Decimal($0), currencyCode: "INR") },
            originalPrice: originalPrice.map { Price(amount: Decimal($0), currencyCode: "INR") },
            isSponsored: false
        )
    }
}
