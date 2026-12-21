import SwiftUI

/// One line of a cart, or of a list saved for later: the product, the options chosen, what it costs, whether it can
/// still be bought, and what it cost when it was added; and, where the app has them, who provides it, its highlights,
/// when it can be delivered, the extras attached to it and its notes.
///
/// The app passes in everything as it has it, and keeps the quantity itself. Every price is for one of the product,
/// whatever the quantity: `price`, `originalPrice` and `previousPrice` alike, so a change in how many never reads as a
/// change in price; the app shows the line's total where it adds the order up, such as in a ``PriceBreakdown``. The
/// kit works out nothing but whether the price changed since the line was added, by comparing the two prices the app
/// gives, and how many the quantity may reach: the app's limit, or the stock left where that's fewer.
///
/// Every sentence that names the app's service, policy or promise is the app's, in its own words: who sells or
/// provides the product, a limit on how many one order may hold, the offers on the line, and what stops it being
/// ordered. The kit adds no extra to a line: an ``AddOn`` is attached only where the app says the person attached it.
/// The kit's logs never write any of these words, an amount or a date.
///
/// ```swift
/// CartLine(
///     id: line.id,
///     title: Text(verbatim: line.name),
///     details: Text(verbatim: "Indigo, M"),
///     image: ImageReference(id: line.photoURL.absoluteString),
///     price: Price(amount: 499, currencyCode: "INR"),
///     previousPrice: Price(amount: 599, currencyCode: "INR"),
///     stock: .limited(remaining: 3)
/// )
/// ```
public struct CartLine: Sendable, Equatable, Identifiable {
    /// The line's identifier. The kit's logs write it only redacted.
    public var id: String
    /// The product's name.
    public var title: Text
    /// The options chosen, such as the colour and the size; nil for none.
    public var details: Text?
    /// Who sells or provides it, in the app's own sentence, such as which store it's sold by; nil for none.
    public var provider: Text?
    /// Short highlights about the line, in the app's words and order, such as a quality check it passed; none by
    /// default.
    public var highlights: [Highlight]
    /// The product's photo; nil to show a placeholder.
    public var image: ImageReference?
    /// What one of the product costs now, whatever the quantity; nil when there's no price to show.
    public var price: Price?
    /// What one cost before, or its list price or MRP, shown struck through; nil for none.
    public var originalPrice: Price?
    /// The app's words before the original price, such as "MRP", where a listing rule asks it to say which price that
    /// is; nil for none.
    public var originalCaption: Text?
    /// What one cost when the line was added, where the app knows it: a change from it shows under the price. Nil for
    /// none.
    public var previousPrice: Price?
    /// What the app says of the offers on the line, such as how many apply; nil for none.
    public var offersNote: Text?
    /// Whether it can still be bought.
    public var stock: StockStatus
    /// When and for how much it can be delivered, as the app worked it out; nil for none.
    public var delivery: DeliveryEstimate?
    /// The most of it one order may hold; the stock left lowers it where that's fewer. A line holds one at least.
    public var maximumQuantity: Int
    /// The app's words about the most one order may hold, such as its limit per order, for where the quantity stops
    /// at it or the app lowered it; nil for none.
    public var limitNote: Text?
    /// The extras that go with the product, such as installation or a longer warranty, in the app's order; none by
    /// default.
    public var addOns: [AddOn]
    /// What stops the line being ordered as it is, in the app's words, such as an address it can't be delivered to;
    /// nil for none.
    public var issue: Text?

    /// Creates a cart's line.
    ///
    /// - Parameters:
    ///   - id: The line's identifier.
    ///   - title: The product's name.
    ///   - details: The options chosen; none by default.
    ///   - provider: Who sells or provides it, in the app's sentence; none by default.
    ///   - highlights: Short highlights about the line, in order; none by default.
    ///   - image: The product's photo; none by default.
    ///   - price: What one of the product costs now, whatever the quantity, or nil for no price.
    ///   - originalPrice: What one cost before, or its list price; none by default.
    ///   - originalCaption: The app's words before the original price; none by default.
    ///   - previousPrice: What one cost when the line was added; none by default.
    ///   - offersNote: What the app says of the offers on the line; none by default.
    ///   - stock: Whether it can still be bought; in stock by default.
    ///   - delivery: When and for how much it can be delivered; none by default.
    ///   - maximumQuantity: The most of it one order may hold; 10 by default.
    ///   - limitNote: The app's words about the most one order may hold; none by default.
    ///   - addOns: The extras that go with the product, in order; none by default.
    ///   - issue: What stops the line being ordered as it is; none by default.
    public init(
        id: String,
        title: Text,
        details: Text? = nil,
        provider: Text? = nil,
        highlights: [Highlight] = [],
        image: ImageReference? = nil,
        price: Price?,
        originalPrice: Price? = nil,
        originalCaption: Text? = nil,
        previousPrice: Price? = nil,
        offersNote: Text? = nil,
        stock: StockStatus = .inStock,
        delivery: DeliveryEstimate? = nil,
        maximumQuantity: Int = 10,
        limitNote: Text? = nil,
        addOns: [AddOn] = [],
        issue: Text? = nil
    ) {
        self.id = id
        self.title = title
        self.details = details
        self.provider = provider
        self.highlights = highlights
        self.image = image
        self.price = price
        self.originalPrice = originalPrice
        self.originalCaption = originalCaption
        self.previousPrice = previousPrice
        self.offersNote = offersNote
        self.stock = stock
        self.delivery = delivery
        self.maximumQuantity = maximumQuantity
        self.limitNote = limitNote
        self.addOns = addOns
        self.issue = issue
    }
}
