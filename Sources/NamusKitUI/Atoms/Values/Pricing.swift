import Foundation

/// How something is priced: one price, or a range from a lowest to a highest price, paid once or per hour, day, week,
/// month or year, as a service costs "₹500 – ₹800" and a flat "₹15,000/month".
///
/// A range's two ends are in order and in one currency. Made from two prices in either order, the lower comes first;
/// two the kit's views show alike are one price, as a price that came through a `Double` and the same price written
/// exactly are; and two prices in different currencies make no pricing, since no range spans two currencies. The value
/// does no formatting: ``PriceText`` shows it in the person's locale.
///
/// ```swift
/// let rent = Pricing(amount: 15_000, currencyCode: "INR", period: .month)  // ₹15,000/month
/// let repair = Pricing(
///     price: Price(amount: 500, currencyCode: "INR"),
///     highestPrice: Price(amount: 800, currencyCode: "INR")
/// )                                                                        // ₹500 – ₹800
/// PriceText(rent)
/// ```
public struct Pricing: Sendable, Hashable {
    /// How often a price is paid.
    public enum Period: Sendable, Hashable, CaseIterable {
        /// Each hour.
        case hour
        /// Each day.
        case day
        /// Each week.
        case week
        /// Each month.
        case month
        /// Each year.
        case year
    }

    /// The price, or a range's lowest.
    public let price: Price
    /// A range's highest price, higher than ``price`` and in its currency; nil for one price.
    public let highestPrice: Price?
    /// How often it's paid; nil for once.
    public let period: Period?

    /// Creates the pricing of a price, or of a range between two, paid once or per `period`.
    ///
    /// - Parameters:
    ///   - price: The price, or one end of a range.
    ///   - highestPrice: The other end of a range, normally the highest. The two are kept lowest first, whichever order
    ///     they come in, and as one price where the kit's views show them alike. None by default, for one price.
    ///   - period: How often it's paid; none by default, for once.
    /// - Returns: nil where the two ends are in different currencies.
    public init?(price: Price, highestPrice: Price? = nil, period: Period? = nil) {
        guard let other = highestPrice else {
            self.init(ordered: price, highest: nil, period: period)
            return
        }
        guard other.currencyCode == price.currencyCode else { return nil }
        // Ordered as the two show, by the one comparison of prices, so ends shown alike are never a range.
        if other.isHigher(than: price) {
            self.init(ordered: price, highest: other, period: period)
        } else if price.isHigher(than: other) {
            self.init(ordered: other, highest: price, period: period)
        } else {
            self.init(ordered: price, highest: nil, period: period)
        }
    }

    /// Creates the pricing of one amount, paid once or per `period`.
    ///
    /// - Parameters:
    ///   - amount: The amount, in the currency's main unit.
    ///   - currencyCode: The currency, as an ISO 4217 code; kept in upper case.
    ///   - period: How often it's paid; none by default, for once.
    public init(amount: Decimal, currencyCode: String, period: Period? = nil) {
        self.init(ordered: Price(amount: amount, currencyCode: currencyCode), highest: nil, period: period)
    }

    /// Creates the pricing of one price, paid once.
    ///
    /// - Parameter price: The price.
    public init(_ price: Price) {
        self.init(ordered: price, highest: nil, period: nil)
    }

    /// The pricing from `price` to `highest`, which is higher and in its currency, or of `price` alone.
    private init(ordered price: Price, highest: Price?, period: Period?) {
        self.price = price
        self.highestPrice = highest
        self.period = period
    }

    /// The price, where it's one price paid once; nil for a range or a price per period.
    public var single: Price? {
        highestPrice == nil && period == nil ? price : nil
    }
}
