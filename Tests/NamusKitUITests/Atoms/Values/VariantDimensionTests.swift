import SwiftUI
import Testing
@testable import NamusKitUI

struct VariantDimensionTests {
    @Test("An option has no price of its own unless the app gives one, so it costs what the product costs")
    func noPriceOfItsOwn() {
        let option = VariantDimension.Option(id: "64", name: Text(verbatim: "64 GB"))
        #expect(option.price == nil)
        #expect(option.originalPrice == nil)
        #expect(option.discountFraction == nil)
    }

    @Test("An option keeps the price the app gives it, and the price it sold at before")
    func ownPrice() {
        let option = Self.storage(price: 79_900, originalPrice: 89_900)
        #expect(option.price == Self.rupees(79_900))
        #expect(option.originalPrice == Self.rupees(89_900))
    }

    /// ₹79,900 down from ₹99,900 saves ₹20,000, 20.02%: shown as 20%, never rounded up.
    @Test("An option's discount is its own, rounded down to a whole percent, from the price it sold at before")
    func discount() {
        #expect(Self.storage(price: 79_900, originalPrice: 99_900).discountFraction == Decimal(string: "0.2"))
        #expect(Self.storage(price: 99_500, originalPrice: 100_000).discountFraction == nil, "under 1%")
        #expect(Self.storage(price: 99_900, originalPrice: 79_900).discountFraction == nil, "it costs more")
        #expect(Self.storage(price: nil, originalPrice: 99_900).discountFraction == nil, "no price of its own")
        #expect(Self.storage(price: 79_900, originalPrice: nil).discountFraction == nil, "nothing it sold at before")
    }

    /// A picker draws an option again only when its value changes: a price that didn't count would leave the old one
    /// showing.
    @Test("Two options that differ only in their price, or only in the price before, are different options")
    func pricesCount() {
        let plain = Self.storage(price: 79_900, originalPrice: 89_900)
        #expect(Self.storage(price: 84_900, originalPrice: 89_900) != plain)
        #expect(Self.storage(price: 79_900, originalPrice: 99_900) != plain)
        #expect(Self.storage(price: 79_900, originalPrice: 89_900) == plain)
    }

    /// A storage option with prices in rupees.
    private static func storage(price: Decimal?, originalPrice: Decimal?) -> VariantDimension.Option {
        VariantDimension.Option(
            id: "128",
            name: Text(verbatim: "128 GB"),
            price: price.map(rupees),
            originalPrice: originalPrice.map(rupees)
        )
    }

    /// `amount` in rupees.
    private static func rupees(_ amount: Decimal) -> Price {
        Price(amount: amount, currencyCode: "INR")
    }
}
