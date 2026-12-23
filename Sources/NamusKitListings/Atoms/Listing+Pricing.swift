import Foundation

extension Listing {
    /// What a listing asks for: an amount in a currency, once or per period, fixed or open to offers.
    ///
    /// Amounts are `Decimal`s in the currency's main unit, as the backend sends them: 499.5 euros is 499.5.
    ///
    /// ```swift
    /// Listing.Pricing(amount: 450, currencyCode: "EUR", isNegotiable: true)          // a bicycle
    /// Listing.Pricing(amount: 900, currencyCode: "EUR", period: .month)              // a flat to rent
    /// Listing.Pricing(amount: 12, upperAmount: 15, currencyCode: "EUR", period: .hour) // a job's pay
    /// ```
    public struct Pricing: Sendable, Hashable, Codable {
        /// The price, or the lower end of a range.
        public var amount: Decimal
        /// The upper end of a range, as for pay; nil for one price.
        public var upperAmount: Decimal?
        /// The currency, as an ISO 4217 code such as "EUR".
        public var currencyCode: String
        /// How often the amount is due, as for rent or pay; nil when it's paid once.
        public var period: Period?
        /// Whether the owner takes offers below the price.
        public var isNegotiable: Bool

        /// Creates a price.
        ///
        /// - Parameters:
        ///   - amount: The price, or the lower end of a range.
        ///   - upperAmount: The upper end of a range; nil for one price.
        ///   - currencyCode: The currency, as an ISO 4217 code.
        ///   - period: How often it's due; nil when it's paid once.
        ///   - isNegotiable: Whether the owner takes offers below it.
        public init(
            amount: Decimal,
            upperAmount: Decimal? = nil,
            currencyCode: String,
            period: Period? = nil,
            isNegotiable: Bool = false
        ) {
            self.amount = amount
            self.upperAmount = upperAmount
            self.currencyCode = currencyCode
            self.period = period
            self.isNegotiable = isNegotiable
        }

        /// The currency a price takes when the app names none: the one `locale` uses, or "XXX", ISO 4217's code for
        /// no currency, when the locale has none, so the kit never picks a country's money for an app.
        ///
        /// ```swift
        /// let currencyCode = Listing.Pricing.defaultCurrencyCode(for: .current)
        /// ```
        public static func defaultCurrencyCode(for locale: Locale) -> String {
            locale.currency?.identifier ?? "XXX"
        }
    }
}

extension Listing.Pricing {
    /// How often an amount is due.
    public enum Period: String, Sendable, Hashable, Codable, CaseIterable {
        /// Every hour, as for pay by the hour.
        case hour
        /// Every day.
        case day
        /// Every week.
        case week
        /// Every month, as for rent.
        case month
        /// Every year.
        case year
    }
}
