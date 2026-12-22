import SwiftUI

/// One way a product varies, such as its colour, its size or its storage, with the options it comes in.
///
/// The app passes in the options in its order, each with its stock, as it has it, and its own price where it costs
/// something other than the product does, such as a larger storage. The kit adds none and works out nothing but how
/// to show them: as swatches where every option has one, else as chips with their names.
///
/// ```swift
/// VariantDimension(
///     id: "size",
///     title: Text("Size"),
///     options: sizes.map { VariantDimension.Option(id: $0.id, name: Text(verbatim: $0.name), stock: $0.stock) },
///     offersSizeChart: true
/// )
/// ```
public struct VariantDimension: Sendable, Equatable, Identifiable {
    /// One option of a dimension, such as Navy or M.
    public struct Option: Sendable, Equatable, Identifiable {
        /// What tells the option from the others in its dimension.
        public var id: String
        /// Its name, such as "Navy" or "M": what shows, and what VoiceOver reads.
        public var name: Text
        /// Its colour or pattern, where it has one; nil for an option in words alone.
        public var swatch: SwatchFill?
        /// Whether it can be had now, and how many are left where few are.
        public var stock: StockStatus
        /// What it costs, where that differs from the product's price, as a larger size's may; nil where it costs
        /// what the product costs.
        public var price: Price?
        /// The price it sold at before, where it's on sale; nil where it isn't. Give only a price it really sold at.
        public var originalPrice: Price?

        /// Creates an option.
        ///
        /// - Parameters:
        ///   - id: What tells it from the others.
        ///   - name: Its name, such as "Navy" or "M".
        ///   - swatch: Its colour or pattern; none by default.
        ///   - stock: Whether it can be had now; in stock by default.
        ///   - price: What it costs, where that differs from the product's price; none by default.
        ///   - originalPrice: The price it sold at before, where it's on sale; none by default.
        public init(
            id: String,
            name: Text,
            swatch: SwatchFill? = nil,
            stock: StockStatus = .inStock,
            price: Price? = nil,
            originalPrice: Price? = nil
        ) {
            self.id = id
            self.name = name
            self.swatch = swatch
            self.stock = stock
            self.price = price
            self.originalPrice = originalPrice
        }

        /// The option's own discount to show, from ``originalPrice`` to ``price``: rounded down to a whole percent,
        /// and nil under 1% or without both prices. See ``Price/discountFraction(from:)``.
        public var discountFraction: Decimal? {
            guard let price, let originalPrice else { return nil }
            return price.discountFraction(from: originalPrice)
        }
    }

    /// What tells the dimension from the others; the key of its choice in a variant picker's selection.
    public var id: String
    /// What varies, such as "Colour" or "Size".
    public var title: Text
    /// The options, in the app's order.
    public var options: [Option]
    /// Whether a choice is needed before the product can be bought.
    public var isRequired: Bool
    /// Whether a size chart is offered beside the dimension, where the app shows one.
    public var offersSizeChart: Bool

    /// Creates a dimension.
    ///
    /// - Parameters:
    ///   - id: What tells it from the others.
    ///   - title: What varies, such as "Size".
    ///   - options: The options, in order.
    ///   - isRequired: Whether a choice is needed before buying; true by default.
    ///   - offersSizeChart: Whether a size chart is offered beside it; false by default.
    public init(
        id: String,
        title: Text,
        options: [Option],
        isRequired: Bool = true,
        offersSizeChart: Bool = false
    ) {
        self.id = id
        self.title = title
        self.options = options
        self.isRequired = isRequired
        self.offersSizeChart = offersSizeChart
    }
}
