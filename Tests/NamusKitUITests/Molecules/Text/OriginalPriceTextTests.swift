import Foundation
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

struct OriginalPriceTextTests {
    @Test("The original price is formatted as the price people pay is, so the two line up")
    func sameFormat() throws {
        let india = Locale(identifier: "en_IN")
        #expect(PriceTextTests.shown(Price(amount: 1_999, currencyCode: "INR"), in: india) == "₹1,999")
        let fractional = Price(amount: try #require(Decimal(string: "999.9")), currencyCode: "INR")
        #expect(PriceTextTests.shown(fractional, in: india) == "₹999.90")
        #expect(PriceTextTests.shown(Price(amount: Decimal(2469.12), currencyCode: "INR"), in: india) == "₹2,469.12")
    }
}

@MainActor
struct OriginalPriceAccessibilityTests {
    @Test("VoiceOver reads an original price as one element: its caption, then Original price and the amount in words")
    func reading() {
        let price = Price(amount: 1_999, currencyCode: "INR")
        let words = PriceTextTests.spoken(price, in: Locale(identifier: "en_IN"))
        #expect(OriginalPriceText.amountAccessibility(price).englishLabel == "Original price \(words)")
        #expect(OriginalPriceText.accessibility == ViewAccessibility(element: .combined))
    }
}
