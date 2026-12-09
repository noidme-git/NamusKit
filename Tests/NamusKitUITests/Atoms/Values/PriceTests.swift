import Foundation
import Testing
@testable import NamusKitUI

struct PriceTests {
    /// A price, the price before, both written as decimal strings so no `Double` rounds them, and the discount shown.
    struct DiscountCase: CustomTestStringConvertible {
        var price: String
        var original: String
        var shown: String?

        var testDescription: String {
            "\(price) from \(original) shows \(shown ?? "no discount")"
        }
    }

    @Test("A discount is rounded down to a whole percent, and hidden under 1%", arguments: [
        DiscountCase(price: "499", original: "999", shown: "0.5"),
        DiscountCase(price: "71", original: "100", shown: "0.29"),
        DiscountCase(price: "70", original: "100", shown: "0.3"),
        DiscountCase(price: "1", original: "3", shown: "0.66"),
        DiscountCase(price: "0.1", original: "0.3", shown: "0.66"),
        DiscountCase(price: "99", original: "100", shown: "0.01"),
        DiscountCase(price: "99.01", original: "100", shown: nil),
        DiscountCase(price: "99.5", original: "100", shown: nil),
        DiscountCase(price: "0", original: "100", shown: "1"),
        DiscountCase(price: "1999.99", original: "2999", shown: "0.33")
    ])
    func discount(of testCase: DiscountCase) throws {
        let price = try Self.rupees(testCase.price)
        let original = try Self.rupees(testCase.original)
        let shown = try testCase.shown.map { try #require(Decimal(string: $0)) }
        #expect(price.discountFraction(from: original) == shown)
    }

    @Test("A price that isn't lower than the original shows no discount", arguments: [
        ("100", "100"),
        ("120", "100"),
        ("50", "0"),
        ("50", "-10"),
        ("-5", "100")
    ])
    func noDiscount(price: String, original: String) throws {
        #expect(try Self.rupees(price).discountFraction(from: Self.rupees(original)) == nil)
    }

    @Test("Prices in different currencies show no discount")
    func differentCurrencies() {
        let price = Price(amount: 10, currencyCode: "USD")
        let original = Price(amount: 999, currencyCode: "INR")
        #expect(price.discountFraction(from: original) == nil)
    }

    @Test("The shown discount rule keeps whole percents from 1% to 100%", arguments: [
        ("0.999", "0.99"),
        ("1", "1"),
        ("0.0100", "0.01"),
        ("0.00999", nil),
        ("1.01", nil),
        ("-0.2", nil)
    ])
    func shownDiscount(exact: String, shown: String?) throws {
        let exact = try #require(Decimal(string: exact))
        let shown = try shown.map { try #require(Decimal(string: $0)) }
        #expect(Price.shownDiscount(exact) == shown)
    }

    @Test("A currency code is kept in upper case, so its case never hides a discount")
    func currencyCodeCase() {
        var price = Price(amount: 499, currencyCode: "inr")
        #expect(price.currencyCode == "INR")
        #expect(price.discountFraction(from: Price(amount: 999, currencyCode: "INR")) == Decimal(string: "0.5"))
        #expect(price == Price(amount: 499, currencyCode: "INR"))
        price.currencyCode = "usd"
        #expect(price.currencyCode == "USD")
    }

    @Test("Two prices are equal when both their amounts and currencies are")
    func equality() {
        #expect(Price(amount: 499, currencyCode: "INR") == Price(amount: 499, currencyCode: "INR"))
        #expect(Price(amount: 499, currencyCode: "INR") != Price(amount: 499, currencyCode: "USD"))
        #expect(Price(amount: 499, currencyCode: "INR") != Price(amount: 500, currencyCode: "INR"))
    }

    /// An amount in rupees, written as a decimal string.
    private static func rupees(_ amount: String) throws -> Price {
        Price(amount: try #require(Decimal(string: amount)), currencyCode: "INR")
    }
}
