import SwiftUI

/// A plan to pay in installments, as the app or its payment provider worked it out: monthly, as in an EMI plan, or
/// every two weeks, as in a pay-in-four plan.
///
/// The kit computes nothing here and decides no eligibility: every amount and rate comes from the app, so what a
/// person reads is what they will pay, and why a plan can't be chosen is the app's to say, in its own words.
///
/// Two plans are equal when every field is, the reason too. A plan hashes by its identifier alone, since a reason, a
/// `Text`, can't be hashed: equal plans have equal identifiers, so they hash alike.
///
/// ```swift
/// InstallmentPlan(
///     id: "6-months",
///     paymentCount: 6,
///     payment: Price(amount: 1_250, currencyCode: "INR"),
///     interest: Price(amount: 0, currencyCode: "INR"),
///     total: Price(amount: 7_500, currencyCode: "INR"),
///     isInterestWaived: true
/// )
/// InstallmentPlan(
///     id: "pay-in-4",
///     paymentCount: 4,
///     payment: Price(amount: 25, currencyCode: "USD"),
///     interval: DateComponents(day: 14),
///     interest: Price(amount: 0, currencyCode: "USD"),
///     total: Price(amount: 100, currencyCode: "USD"),
///     isEligible: false,
///     ineligibleReason: Text("Orders over $35")
/// )
/// ```
public struct InstallmentPlan: Sendable, Hashable, Identifiable {
    /// The plan's identifier. The kit's logs write it only redacted.
    public var id: String
    /// How many payments the plan takes.
    public var paymentCount: Int
    /// What each payment is.
    public var payment: Price
    /// How long there is between one payment and the next, such as a month or 14 days.
    public var interval: DateComponents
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
    /// Why the person can't choose it, in the app's words, such as the least an order needs or a card it doesn't take,
    /// for while it isn't eligible; nil for none.
    public var ineligibleReason: Text?

    /// Creates a plan.
    ///
    /// - Parameters:
    ///   - id: The plan's identifier.
    ///   - paymentCount: How many payments it takes.
    ///   - payment: What each payment is.
    ///   - interval: How long there is between payments; a month by default.
    ///   - interest: The interest it charges in all.
    ///   - annualInterestRate: The interest rate a year, as a fraction; none by default.
    ///   - total: What the person pays in all.
    ///   - isInterestWaived: Whether the interest is waived; false by default.
    ///   - isEligible: Whether the person can choose it; true by default.
    ///   - ineligibleReason: Why the person can't choose it; none by default.
    public init(
        id: String,
        paymentCount: Int,
        payment: Price,
        interval: DateComponents = DateComponents(month: 1),
        interest: Price,
        annualInterestRate: Decimal? = nil,
        total: Price,
        isInterestWaived: Bool = false,
        isEligible: Bool = true,
        ineligibleReason: Text? = nil
    ) {
        self.id = id
        self.paymentCount = paymentCount
        self.payment = payment
        self.interval = interval
        self.interest = interest
        self.annualInterestRate = annualInterestRate
        self.total = total
        self.isInterestWaived = isInterestWaived
        self.isEligible = isEligible
        self.ineligibleReason = ineligibleReason
    }

    /// Whether two plans are the same in every field, their reasons too.
    public static func == (lhs: InstallmentPlan, rhs: InstallmentPlan) -> Bool {
        lhs.id == rhs.id
            && lhs.paymentCount == rhs.paymentCount
            && lhs.payment == rhs.payment
            && lhs.interval == rhs.interval
            && lhs.interest == rhs.interest
            && lhs.annualInterestRate == rhs.annualInterestRate
            && lhs.total == rhs.total
            && lhs.isInterestWaived == rhs.isInterestWaived
            && lhs.isEligible == rhs.isEligible
            && lhs.ineligibleReason == rhs.ineligibleReason
    }

    /// Hashes the identifier: equal plans have equal identifiers, so they hash alike.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
