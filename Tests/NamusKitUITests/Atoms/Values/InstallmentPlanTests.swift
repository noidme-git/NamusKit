import SwiftUI
import Testing
@testable import NamusKitUI

struct InstallmentPlanTests {
    @Test("A plan is paid monthly unless the app gives another interval")
    func monthlyByDefault() {
        let rupees = Price(amount: 1_250, currencyCode: "INR")
        let plan = InstallmentPlan(id: "6-months", paymentCount: 6, payment: rupees, interest: rupees, total: rupees)
        #expect(plan.interval == DateComponents(month: 1))
    }

    @Test("A plan can be paid every two weeks")
    func everyTwoWeeks() {
        let dollars = Price(amount: 25, currencyCode: "USD")
        let plan = InstallmentPlan(
            id: "pay-in-4",
            paymentCount: 4,
            payment: dollars,
            interval: DateComponents(day: 14),
            interest: Price(amount: 0, currencyCode: "USD"),
            total: Price(amount: 100, currencyCode: "USD")
        )
        #expect(plan.paymentCount == 4)
        #expect(plan.interval == DateComponents(day: 14))
    }

    @Test("A plan gives no reason it can't be chosen unless the app does")
    func noReasonByDefault() {
        #expect(Self.plan(isEligible: false).ineligibleReason == nil)
    }

    @Test("A plan the person can't choose keeps the app's reason, in the app's words")
    func reasonKept() {
        let plan = Self.plan(isEligible: false, ineligibleReason: Text(verbatim: "Orders over ₹3,000"))
        #expect(!plan.isEligible)
        #expect(plan.ineligibleReason == Text(verbatim: "Orders over ₹3,000"))
    }

    /// A reason, a `Text`, can't be hashed, yet a plan is still a value a set or a picker's selection holds.
    @Test("Two plans that differ only in their reason are different plans, and equal plans are one in a set")
    func reasonCountsAndHashes() {
        let plain = Self.plan(isEligible: false)
        let reasoned = Self.plan(isEligible: false, ineligibleReason: Text(verbatim: "Not on this card"))
        let again = Self.plan(isEligible: false, ineligibleReason: Text(verbatim: "Not on this card"))
        #expect(reasoned != plain)
        #expect(reasoned == again)
        #expect(reasoned.hashValue == again.hashValue, "equal plans hash alike")
        #expect(Set([reasoned, again]).count == 1)
        #expect(Set([reasoned, plain]).count == 2)
        #expect(Set([reasoned, Self.plan(isEligible: true)]).count == 2, "eligibility still counts")
    }

    /// A plan of six monthly payments in rupees that the person may or may not choose.
    private static func plan(isEligible: Bool, ineligibleReason: Text? = nil) -> InstallmentPlan {
        let rupees = Price(amount: 1_250, currencyCode: "INR")
        return InstallmentPlan(
            id: "6-months",
            paymentCount: 6,
            payment: rupees,
            interest: Price(amount: 0, currencyCode: "INR"),
            total: Price(amount: 7_500, currencyCode: "INR"),
            isEligible: isEligible,
            ineligibleReason: ineligibleReason
        )
    }
}
