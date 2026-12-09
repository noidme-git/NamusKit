import Foundation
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
}
