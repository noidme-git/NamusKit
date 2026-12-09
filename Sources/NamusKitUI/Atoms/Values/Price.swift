import Foundation

/// An amount of money to show: a price, a fee, a monthly payment, a total.
///
/// The amount is a `Decimal`, never a `Double`, so ₹0.10 stays exactly ₹0.10 however it is added up, and the currency
/// is an ISO 4217 code. The value does no formatting: the kit's views show it in the person's locale, so ₹100000 reads
/// "₹1,00,000" in India.
///
/// ```swift
/// let price = Price(amount: 499, currencyCode: "INR")
/// let original = Price(amount: 999, currencyCode: "INR")
/// price.discountFraction(from: original) // 0.5, shown as "50% off"
/// ```
///
/// Make an amount with a fractional part from whole minor units, `Decimal(49_999) / 100`, or with `Decimal(string:)`:
/// a floating-point literal such as `499.99` passes through `Double` on its way to `Decimal` and can arrive a little
/// off.
public struct Price: Sendable, Hashable {
    /// The amount, in the currency's main unit: 499.5 is ₹499.50.
    public var amount: Decimal
    /// The currency, as an upper-case ISO 4217 code such as "INR" or "USD". A code given in lower case is kept in upper
    /// case, so "inr" and "INR" are the same currency.
    public var currencyCode: String {
        get { upperCaseCurrencyCode }
        set { upperCaseCurrencyCode = newValue.uppercased() }
    }

    private var upperCaseCurrencyCode: String

    /// Creates an amount of money.
    ///
    /// - Parameters:
    ///   - amount: The amount, in the currency's main unit.
    ///   - currencyCode: The currency, as an ISO 4217 code; kept in upper case.
    public init(amount: Decimal, currencyCode: String) {
        self.amount = amount
        self.upperCaseCurrencyCode = currencyCode.uppercased()
    }

    /// How much less this price is than `original`, as the fraction a discount badge shows: 0.5 is "50% off".
    ///
    /// The fraction is rounded down to a whole percent, so a badge never promises more than the real saving, for any
    /// original under 2×10^10 of the currency's minor units (₹20 crore, $200 million; see ``shownDiscount(_:)``), and
    /// a saving under 1% gives nil, so no badge shows "0% off". It's nil too when this price isn't lower than
    /// `original`, when `original` is zero or less, or when the two are in different currencies. The kit computes
    /// only this displayed percentage; what the original price is, and whether the saving is real, is the app's.
    ///
    /// - Parameter original: The price before the discount, such as the list price or the MRP.
    /// - Returns: The saving as a fraction of `original`, from 0.01 to 1, in whole percents; or nil when there's no
    ///   discount to show.
    public func discountFraction(from original: Price) -> Decimal? {
        guard currencyCode == original.currencyCode,
              original.amount > 0,
              amount >= 0,
              amount < original.amount
        else { return nil }
        return Self.shownDiscount((original.amount - amount) / original.amount)
    }

    /// The discount a badge shows for an exact `fraction`: rounded down to a whole percent, and nil under 1% or above
    /// 100%. The one owner of that rule, for ``discountFraction(from:)`` and the views that show a discount.
    ///
    /// The fraction is first settled to ``settledPlaces`` decimal places, which takes away the error a floating-point
    /// literal brings into a `Decimal` (`0.57` arrives as 0.5699999999999998976, which would show as 56%). Settling
    /// lifts a fraction less than 5×10^-13 below a whole percent into it. Two prices in a currency's minor units, with
    /// an original of `n` of them, are never closer than 1/(100·n) below a whole percent, so settling never lifts a
    /// real saving into the next percent while the original is under 2×10^10 minor units: ₹20 crore, or $200 million.
    /// Above that, a saving that close below a whole percent can show one percent more.
    static func shownDiscount(_ fraction: Decimal) -> Decimal? {
        guard fraction <= 1 else { return nil }
        var exact = fraction
        var settled = Decimal()
        NSDecimalRound(&settled, &exact, settledPlaces, .plain)
        var wholePercents = Decimal()
        NSDecimalRound(&wholePercents, &settled, 2, .down)
        return wholePercents >= onePercent ? wholePercents : nil
    }

    /// The decimal places a discount's fraction is settled to before it's rounded down: finer than any saving between
    /// prices under 2×10^10 minor units, far coarser than a `Double`'s error.
    static let settledPlaces = 12

    /// 0.01, exactly.
    private static let onePercent = Decimal(sign: .plus, exponent: -2, significand: 1)
}
