import SwiftUI

/// What a product card shows about a product: in a grid, a list, a cart or a deal.
///
/// The app passes in everything as it has it. The kit adds no lines and works out nothing but the discount a badge
/// shows, so the card never shows a price, a saving or a stock level the app didn't give. Whether a product is a paid
/// placement has no default: a sponsored product is always labelled.
///
/// The notes and the delivery belong after the price, in the order the app gives the notes, wherever a view shows
/// them: ``ProductCard`` shows the delivery in its compact form and as many notes as its style keeps room for.
///
/// Its price is a ``Pricing``: one price, or a range, such as a product's across its sizes or a service's, paid once or
/// per period, such as a rent's. The price it sold at before is struck through, with the discount from it, only beside
/// one price paid once: a range or a price per period has no one price to measure a discount to.
///
/// ```swift
/// ProductSummary(
///     id: product.id,
///     title: Text(verbatim: product.name),
///     image: ImageReference(id: product.photoURL.absoluteString, accessibilityLabel: Text("Front")),
///     price: Pricing(amount: 499, currencyCode: "INR"),
///     originalPrice: Price(amount: 999, currencyCode: "INR"),
///     highlights: [Highlight(Text("Bestseller"))],
///     stock: .limited(remaining: 3),
///     isSponsored: false
/// )
/// ```
public struct ProductSummary: Sendable, Equatable, Identifiable {
    /// The product's identifier. The kit's logs write it only redacted.
    public var id: String
    /// The product's name.
    public var title: Text
    /// A line under the name, such as the brand or the variant; nil for none.
    public var subtitle: Text?
    /// The product's photo; nil to show a placeholder.
    public var image: ImageReference?
    /// What it costs now: one price, or a range, paid once or per period; nil when there's no price to show, such as
    /// while it's unavailable.
    public var price: Pricing?
    /// What it cost before, or its list price or MRP, shown struck through beside one price paid once; nil for none.
    public var originalPrice: Price?
    /// Short lines about the offer, in the app's words and order, such as a bank offer or how many bought it over a
    /// period the app states.
    public var notes: [Highlight]
    /// When and for how much it can be delivered, as the app worked it out; nil for none.
    public var delivery: DeliveryEstimate?
    /// What buyers rated it; nil to show no rating.
    public var rating: RatingSummary?
    /// Highlights shown on the card, in order.
    public var highlights: [Highlight]
    /// Whether it can be bought now.
    public var stock: StockStatus
    /// Whether the product is shown because someone paid for it; a sponsored product is always labelled.
    public var isSponsored: Bool
    /// The colours or patterns it comes in, in order.
    public var swatches: [SwatchFill]
    /// The most of it one order may hold; the stock left lowers it where that's fewer. A card's stepper stops there.
    public var maximumQuantity: Int

    /// Creates a product summary.
    ///
    /// - Parameters:
    ///   - id: The product's identifier.
    ///   - title: The product's name.
    ///   - subtitle: A line under the name; none by default.
    ///   - image: The product's photo; none by default.
    ///   - price: What it costs now, one price or a range, paid once or per period; or nil for no price.
    ///   - originalPrice: What it cost before, or its list price, shown beside one price paid once; none by default.
    ///   - notes: Short lines about the offer, in order; none by default.
    ///   - delivery: When and for how much it can be delivered; none by default.
    ///   - rating: What buyers rated it; none by default.
    ///   - highlights: Highlights shown on the card; none by default.
    ///   - stock: Whether it can be bought now; in stock by default.
    ///   - isSponsored: Whether someone paid for it to be shown. It has no default, so no paid placement goes
    ///     unlabelled by accident.
    ///   - swatches: The colours or patterns it comes in; none by default.
    ///   - maximumQuantity: The most of it one order may hold; 10 by default.
    public init(
        id: String,
        title: Text,
        subtitle: Text? = nil,
        image: ImageReference? = nil,
        price: Pricing?,
        originalPrice: Price? = nil,
        notes: [Highlight] = [],
        delivery: DeliveryEstimate? = nil,
        rating: RatingSummary? = nil,
        highlights: [Highlight] = [],
        stock: StockStatus = .inStock,
        isSponsored: Bool,
        swatches: [SwatchFill] = [],
        maximumQuantity: Int = 10
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.image = image
        self.price = price
        self.originalPrice = originalPrice
        self.notes = notes
        self.delivery = delivery
        self.rating = rating
        self.highlights = highlights
        self.stock = stock
        self.isSponsored = isSponsored
        self.swatches = swatches
        self.maximumQuantity = maximumQuantity
    }

    /// The discount to show, from ``originalPrice`` to ``price``: rounded down to a whole percent, and nil under 1%,
    /// without both prices, or where the price is a range or paid per period. See ``Price/discountFraction(from:)``.
    public var discountFraction: Decimal? {
        guard let price = price?.single, let originalPrice else { return nil }
        return price.discountFraction(from: originalPrice)
    }
}
