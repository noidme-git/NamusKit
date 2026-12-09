import Foundation

/// A plan to pay in monthly installments (an EMI plan), as the app or its payment provider worked it out.
///
/// The kit computes nothing here and decides no eligibility: every amount and rate comes from the app, so what a
/// person reads is what they will pay.
///
/// ```swift
/// InstallmentPlan(
///     id: "6-months",
///     months: 6,
///     monthlyPayment: Price(amount: 1_250, currencyCode: "INR"),
///     interest: Price(amount: 0, currencyCode: "INR"),
///     total: Price(amount: 7_500, currencyCode: "INR"),
///     isInterestWaived: true
/// )
/// ```
public struct InstallmentPlan: Sendable, Hashable, Identifiable {
    /// The plan's identifier. The kit's logs write it only redacted.
    public var id: String
    /// How many monthly payments the plan takes.
    public var months: Int
    /// What each monthly payment is.
    public var monthlyPayment: Price
    /// The interest the plan charges in all.
    public var interest: Price
    /// The interest rate a year, as a fraction (0.15 is 15% a year); nil to show none.
    public var annualInterestRate: Decimal?
    /// What the person pays in all, interest included.
    public var total: Price
    /// Whether the interest is waived or refunded, as in a no-cost plan.
    public var isInterestWaived: Bool
    /// Whether the person can choose the plan for this purchase.
    public var isEligible: Bool

    /// Creates a plan.
    ///
    /// - Parameters:
    ///   - id: The plan's identifier.
    ///   - months: How many monthly payments it takes.
    ///   - monthlyPayment: What each monthly payment is.
    ///   - interest: The interest it charges in all.
    ///   - annualInterestRate: The interest rate a year, as a fraction; none by default.
    ///   - total: What the person pays in all.
    ///   - isInterestWaived: Whether the interest is waived; false by default.
    ///   - isEligible: Whether the person can choose it; true by default.
    public init(
        id: String,
        months: Int,
        monthlyPayment: Price,
        interest: Price,
        annualInterestRate: Decimal? = nil,
        total: Price,
        isInterestWaived: Bool = false,
        isEligible: Bool = true
    ) {
        self.id = id
        self.months = months
        self.monthlyPayment = monthlyPayment
        self.interest = interest
        self.annualInterestRate = annualInterestRate
        self.total = total
        self.isInterestWaived = isInterestWaived
        self.isEligible = isEligible
    }
}
