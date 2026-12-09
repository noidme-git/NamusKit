import Foundation
import Testing
@testable import NamusKitUI

struct OriginalPriceTextTests {
    @Test("The original price is formatted as the price people pay is, so the two line up")
    func sameFormat() throws {
        let india = Locale(identifier: "en_IN")
        let mrp = Price(amount: 1_999, currencyCode: "INR")
        #expect(mrp.amount.formatted(PriceFormat.shownStyle(for: mrp).locale(india)) == "₹1,999")
        let fractional = Price(amount: try #require(Decimal(string: "999.9")), currencyCode: "INR")
        #expect(fractional.amount.formatted(PriceFormat.shownStyle(for: fractional).locale(india)) == "₹999.90")
    }
}
