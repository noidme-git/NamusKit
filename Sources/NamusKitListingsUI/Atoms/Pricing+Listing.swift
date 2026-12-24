import Foundation
import NamusKitListings
import NamusKitUI

extension Pricing {
    /// How a listing is priced, as NamusKitUI shows prices: its amount, its range's highest amount, and its period,
    /// in its currency. Whether it's open to offers isn't part of a price: an app shows it beside the price, as a note.
    ///
    /// Pure value code: it writes nothing to the log.
    ///
    /// - Parameter pricing: The listing's pricing.
    public init(_ pricing: Listing.Pricing) {
        let price = Price(amount: pricing.amount, currencyCode: pricing.currencyCode)
        let period = pricing.period.map(Period.init)
        // Both ends share the listing's one currency, so the range is always made.
        self = Pricing(
            price: price,
            highestPrice: pricing.upperAmount.map { Price(amount: $0, currencyCode: pricing.currencyCode) },
            period: period
        ) ?? Pricing(amount: pricing.amount, currencyCode: pricing.currencyCode, period: period)
    }
}

extension Pricing.Period {
    /// The period a listing's price is due per.
    fileprivate init(_ period: Listing.Pricing.Period) {
        self = switch period {
        case .hour: .hour
        case .day: .day
        case .week: .week
        case .month: .month
        case .year: .year
        }
    }
}
