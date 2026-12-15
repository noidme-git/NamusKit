import SwiftUI

/// One line of a cart, or of a list saved for later: the product, the options chosen, what it costs, whether it can
/// still be bought, and what it cost when it was added.
///
/// The app passes in everything as it has it, and keeps the quantity itself. The kit works out nothing but whether
/// the price changed since the line was added, by comparing the two prices the app gives, and how many the quantity
/// may reach: the app's limit, or the stock left where that's fewer.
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
    /// The product's photo; nil to show a placeholder.
    public var image: ImageReference?
    /// What the line costs now, as the app works it out for its quantity; nil when there's no price to show.
    public var price: Price?
    /// What it cost before, or its list price or MRP, shown struck through; nil for none.
    public var originalPrice: Price?
    /// What it cost when it was added, where the app knows it: a change from it shows under the price. Nil for none.
    public var previousPrice: Price?
    /// Whether it can still be bought.
    public var stock: StockStatus
    /// The most of it one order may hold; the stock left lowers it where that's fewer. A line holds one at least.
    public var maximumQuantity: Int

    /// Creates a cart's line.
    ///
    /// - Parameters:
    ///   - id: The line's identifier.
    ///   - title: The product's name.
    ///   - details: The options chosen; none by default.
    ///   - image: The product's photo; none by default.
    ///   - price: What the line costs now, or nil for no price.
    ///   - originalPrice: What it cost before, or its list price; none by default.
    ///   - previousPrice: What it cost when it was added; none by default.
    ///   - stock: Whether it can still be bought; in stock by default.
    ///   - maximumQuantity: The most of it one order may hold; 10 by default.
    public init(
        id: String,
        title: Text,
        details: Text? = nil,
        image: ImageReference? = nil,
        price: Price?,
        originalPrice: Price? = nil,
        previousPrice: Price? = nil,
        stock: StockStatus = .inStock,
        maximumQuantity: Int = 10
    ) {
        self.id = id
        self.title = title
        self.details = details
        self.image = image
        self.price = price
        self.originalPrice = originalPrice
        self.previousPrice = previousPrice
        self.stock = stock
        self.maximumQuantity = maximumQuantity
    }
}
