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
/// a floating-point literal such as `19.99` passes through `Double` on its way to `Decimal` and arrives a little off,
/// as 19.98999999999999488. The kit's views and ``discountFraction(from:)`` settle such an amount back to the digits
/// it was written with, but the app's own sums with it carry the error.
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
    /// The fraction is rounded down to a whole percent, so a badge never promises more than the real saving, and a
    /// saving under 1% gives nil, so no badge shows "0% off". The two amounts are first settled to the digits they
    /// really have, as the kit's views settle an amount they show, so prices that came through a `Double` give the
    /// discount they were written with. The fraction between them is then worked out in full and never settled, so
    /// no saving between prices of up to 15 significant digits is lifted into the next percent, however large they
    /// are. It's nil too when this price isn't lower than `original`, when `original` is zero or less, or when the
    /// two are in different currencies. The kit computes only this displayed percentage; what the original price
    /// is, and whether the saving is real, is the app's.
    ///
    /// - Parameter original: The price before the discount, such as the list price or the MRP.
    /// - Returns: The saving as a fraction of `original`, from 0.01 to 1, in whole percents; or nil when there's no
    ///   discount to show.
    public func discountFraction(from original: Price) -> Decimal? {
        let paid = Self.settled(amount)
        guard original.isHigher(than: self), paid >= 0 else { return nil }
        let before = Self.settled(original.amount)
        return Self.wholePercents(of: (before - paid) / before)
    }

    /// Whether this price is higher than `other` as the kit's views show the two: in the same currency, with both
    /// amounts settled to the digits they really have, so a price that came through a `Double` is neither higher nor
    /// lower than the same price written exactly. The one owner of that comparison, for a price struck through as the
    /// one before a deal, for the discount from it, and for a cart line's price change since it was added, so none of
    /// them disagrees with the prices shown.
    func isHigher(than other: Price) -> Bool {
        currencyCode == other.currencyCode && Self.settled(amount) > Self.settled(other.amount)
    }

    /// The discount a badge shows for a `fraction` the app worked out: settled to the digits it really has, then
    /// rounded down to a whole percent, and nil under 1% or above 100%. The one owner of that rule, for the views
    /// that show a discount.
    ///
    /// Settling takes away the error a floating-point literal brings into a `Decimal` (`0.57` arrives as
    /// 0.5699999999999998976, which would show as 56%). It also lifts a fraction less than one unit of its 15th
    /// significant digit below a whole percent into it; ``discountFraction(from:)``, which settles the prices
    /// instead, never does.
    static func shownDiscount(_ fraction: Decimal) -> Decimal? {
        wholePercents(of: settled(fraction))
    }

    /// `fraction` rounded down to a whole percent, or nil under 1% or above 100%.
    private static func wholePercents(of fraction: Decimal) -> Decimal? {
        guard fraction <= 1 else { return nil }
        var exact = fraction
        var wholePercents = Decimal()
        NSDecimalRound(&wholePercents, &exact, 2, .down)
        return wholePercents >= onePercent ? wholePercents : nil
    }

    /// `value` with only the digits it really has: the number with the fewest significant digits that lies less than
    /// one unit of `value`'s 15th significant digit from it. The one owner of that rule, for the views that show an
    /// amount and for discounts.
    ///
    /// A `Double` holds 15 significant digits, and a `Decimal` made from one carries a few more that are only its
    /// error: `Decimal(19.99)` is 19.98999999999999488. Settling gives back 19.99, as it does for any amount of up to
    /// 14 significant digits that came through a `Double`. A value written exactly with up to 15 significant digits,
    /// as every price under 10^13 with two decimals is, comes back unchanged, because no other number of as few digits
    /// lies that close to it; one with more is rounded to 15.
    static func settled(_ value: Decimal) -> Decimal {
        guard value.isFinite, !value.isZero else { return value }
        let leading = leadingExponent(of: value)
        let tolerance = Decimal(sign: .plus, exponent: leading + 1 - doubleDigits, significand: 1)
        var exact = value
        var rounded = Decimal()
        for digits in 1...doubleDigits {
            NSDecimalRound(&rounded, &exact, digits - 1 - leading, .plain)
            if (rounded - value).magnitude < tolerance { break }
        }
        return rounded
    }

    /// The significant digits a `Double` holds: every decimal number of this many digits or fewer survives a trip
    /// through one.
    static let doubleDigits = 15

    /// The power of ten of `value`'s first significant digit: 1 for 19.99, -1 for 0.57. `value` isn't zero.
    private static func leadingExponent(of value: Decimal) -> Int {
        let wholeDigits = value.magnitude.significand
        var count = 1
        while Decimal(sign: .plus, exponent: count, significand: 1) <= wholeDigits {
            count += 1
        }
        return value.exponent + count - 1
    }

    /// 0.01, exactly.
    private static let onePercent = Decimal(sign: .plus, exponent: -2, significand: 1)
}
