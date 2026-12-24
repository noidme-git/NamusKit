import Foundation
import Testing
@testable import NamusKitUI

/// The message text each step of an offer is sent with, the amount written as the kit writes a price.
extension OfferSummaryTests {
    @Test(
        "Each step is sent with the kit's sentence for it, the amount written in the sender's locale",
        arguments: [
            (OfferSummary.Step.make, "Offered ₹4,500"),
            (.counter, "Countered with ₹4,500"),
            (.accept, "Accepted the offer of ₹4,500"),
            (.decline, "Declined the offer"),
            (.withdraw, "Withdrew the offer")
        ]
    )
    func fallbackText(step: OfferSummary.Step, sentence: String) {
        #expect(OfferSummary.fallbackText(for: step, price: Self.rupees, locale: Self.india) == sentence)
    }

    @Test("The amount fills the sentence's placeholder as a price is written: the locale's grouping, exact digits")
    func fallbackAmount() throws {
        let lakh = Price(amount: 1_00_000, currencyCode: "INR")
        #expect(OfferSummary.fallbackText(for: .make, price: lakh, locale: Self.india) == "Offered ₹1,00,000")
        let unitedStates = Locale(identifier: "en_US")
        #expect(OfferSummary.fallbackText(for: .make, price: lakh, locale: unitedStates) == "Offered ₹100,000")
        let cents = Price(amount: try #require(Decimal(string: "24.5")), currencyCode: "USD")
        #expect(OfferSummary.fallbackText(for: .counter, price: cents, locale: unitedStates) == "Countered with $24.50")
        let zero = Price(amount: 0, currencyCode: "INR")
        #expect(OfferSummary.fallbackText(for: .make, price: zero, locale: Self.india) == "Offered ₹0", "never Free")
    }

    @Test("Declining and withdrawing name no amount; a step that names one has no sentence without it")
    func fallbackWithoutAmount() {
        #expect(OfferSummary.fallbackText(for: .decline, price: nil, locale: Self.india) == "Declined the offer")
        #expect(OfferSummary.fallbackText(for: .withdraw, price: nil, locale: Self.india) == "Withdrew the offer")
        for step in [OfferSummary.Step.make, .counter, .accept] {
            #expect(OfferSummary.fallbackText(for: step, price: nil, locale: Self.india) == nil, "\(step)")
        }
    }
}
