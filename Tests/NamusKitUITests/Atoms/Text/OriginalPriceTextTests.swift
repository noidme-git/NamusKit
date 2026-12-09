import Foundation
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
