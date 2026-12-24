import NamusKitUI
import SwiftUI

/// The prices the display samples show, all in rupees: a shirt's, before and after its discount, and what a member
/// pays; its prices before a size or colour is chosen; a rent, alone and from one room's to another's; and an order's
/// price lines.
extension DisplaySampleView {
    /// The shirt's price.
    static let price = Price(amount: 499, currencyCode: "INR")
    /// What the shirt sold at before.
    static let original = Price(amount: 999, currencyCode: "INR")
    /// A product's prices before a size or colour is chosen: from its lowest to its highest, both in rupees.
    static let range = Pricing(price: price, highestPrice: Price(amount: 899, currencyCode: "INR")) ?? Pricing(price)
    /// A rent: 15,000 rupees a month.
    static let rent = Pricing(amount: 15_000, currencyCode: "INR", period: .month)
    /// Rooms to rent, before one is chosen: from the cheapest's rent a month to the dearest's.
    static let rents = Pricing(
        price: Price(amount: 12_000, currencyCode: "INR"),
        highestPrice: Price(amount: 18_000, currencyCode: "INR"),
        period: .month
    ) ?? rent
    /// What a member pays.
    static let memberPrice = Price(amount: 449, currencyCode: "INR")
    /// An order's price lines that add up to its total, ₹1,240, with the ₹200 the person saves as a line of its own.
    static let lines = [
        Fact(id: "items", label: Text(verbatim: "Items (3)"), value: .shown(Text(verbatim: "₹1,400"))),
        Fact(id: "delivery", label: Text(verbatim: "Delivery"), value: .shown(Text(verbatim: "Free"))),
        Fact(id: "packing", label: Text(verbatim: "Packing fee"), value: .shown(Text(verbatim: "₹40"))),
        Fact(id: "discount", label: Text(verbatim: "Discount"), value: .shown(Text(verbatim: "−₹200")))
    ]
    /// What the person saves on the order: its discount line.
    static let savings = Price(amount: 200, currencyCode: "INR")
}
