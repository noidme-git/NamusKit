import SwiftUI

extension CartLine {
    /// An extra that goes with a line's product, such as installation or a longer warranty, with what it costs.
    ///
    /// The person attaches an extra; the kit never does. An add-on is off unless the app says the person attached it,
    /// so no extra reaches an order by default. Its price is for the extra alone, as the app gives it; the kit adds
    /// it to nothing.
    ///
    /// ```swift
    /// CartLine.AddOn(
    ///     id: "installation",
    ///     title: Text("Installation"),
    ///     price: Price(amount: 499, currencyCode: "INR"),
    ///     isAttached: true
    /// )
    /// ```
    public struct AddOn: Sendable, Equatable, Identifiable {
        /// The add-on's identifier. The kit's logs never write it.
        public var id: String
        /// What the extra is, in the app's words.
        public var title: Text
        /// What it costs; nil when there's no price to show.
        public var price: Price?
        /// Whether the person attached it to the line.
        public var isAttached: Bool

        /// Creates an add-on.
        ///
        /// - Parameters:
        ///   - id: The add-on's identifier.
        ///   - title: What the extra is.
        ///   - price: What it costs, or nil for no price.
        ///   - isAttached: Whether the person attached it to the line; false by default, as the kit never attaches
        ///     one.
        public init(id: String, title: Text, price: Price?, isAttached: Bool = false) {
            self.id = id
            self.title = title
            self.price = price
            self.isAttached = isAttached
        }
    }
}
