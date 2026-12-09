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

    @Test("A product is in stock, with no highlights, swatches or rating, unless the app says otherwise")
    func defaults() {
        let product = Self.product(price: 499, originalPrice: nil)
        #expect(product.stock == .inStock)
        #expect(product.highlights.isEmpty)
        #expect(product.swatches.isEmpty)
        #expect(product.rating == nil)
    }

    @Test("A highlight's symbol and tone are part of it, and it takes the accent with no symbol unless given")
    func highlight() {
        let plain = Highlight(Text("Bestseller"))
        #expect(plain.systemImage == nil)
        #expect(plain.tone == .accent)
        #expect(plain != Highlight(Text("Bestseller"), systemImage: "flame"))
        #expect(plain != Highlight(Text("Bestseller"), tone: .success))
    }

    /// A product in rupees, with whole-rupee prices.
    private static func product(price: Int?, originalPrice: Int?) -> ProductSummary {
        ProductSummary(
            id: "product-1",
            title: Text(verbatim: "Product"),
            price: price.map { Price(amount: Decimal($0), currencyCode: "INR") },
            originalPrice: originalPrice.map { Price(amount: Decimal($0), currencyCode: "INR") },
            isSponsored: false
        )
    }
}
