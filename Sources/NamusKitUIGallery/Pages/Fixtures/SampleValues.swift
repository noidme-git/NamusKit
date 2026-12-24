import Foundation
import NamusKitUI
import SwiftUI

/// One of the shop's products, with what its filters match on: its colour, its price and its rating.
struct SampleProduct: Sendable, Equatable, Identifiable {
    /// The product's identifier.
    let id: String
    /// What it's called.
    let name: String
    /// Its colour.
    let colour: SampleColour
    /// What it sells for, in rupees.
    let price: Decimal
    /// Its maximum retail price, inclusive of all taxes, in rupees: what its card and page show the price against.
    let mrp: Decimal
    /// Its average rating, out of five.
    let rating: Double
    /// How many buyers rated it.
    let ratings: Int
    /// How many are left to sell.
    var stock = StockStatus.inStock
    /// Whether the seller pays for its place.
    var isSponsored = false

    /// The product as a card shows it.
    var summary: ProductSummary {
        ProductSummary(
            id: id,
            title: Text(verbatim: name),
            subtitle: Text(verbatim: colour.title),
            image: ImageReference(id: id),
            price: Pricing(SampleShop.rupees(price)),
            originalPrice: mrp > price ? SampleShop.rupees(mrp) : nil,
            rating: ratingSummary,
            stock: stock,
            isSponsored: isSponsored
        )
    }

    /// What buyers rated it.
    var ratingSummary: RatingSummary {
        RatingSummary(average: rating, count: ratings)
    }
}

/// The colours the shop's products come in.
enum SampleColour: String, CaseIterable, Sendable {
    case indigo
    case olive
    case rust
    case charcoal

    /// The colour's name.
    var title: String {
        PageNames.words(rawValue)
    }
}

/// The orders the shop's products can be sorted in.
enum SampleSort: String, CaseIterable, Sendable {
    case relevance
    case priceLowToHigh
    case priceHighToLow
    case rating

    /// The order's name in the sort menu.
    var title: String {
        switch self {
        case .relevance: "Relevance"
        case .priceLowToHigh: "Price: low to high"
        case .priceHighToLow: "Price: high to low"
        case .rating: "Customer rating"
        }
    }
}

/// A way to pay, and the fee it costs, if any.
struct SamplePaymentMethod: Sendable, Equatable, Identifiable {
    /// The method's identifier.
    let id: String
    /// What it's called.
    let title: String
    /// A line about it.
    let detail: String
    /// Where a refund of what was paid this way goes back to, as a sentence names it: "bank account" or "card".
    let refundsTo: String
    /// What paying this way costs, in rupees; nil for nothing.
    var fee: Decimal?

    /// Whether this is paying at the door, which the shop limits to smaller orders.
    var isPayOnDelivery: Bool {
        id == "payOnDelivery"
    }
}
