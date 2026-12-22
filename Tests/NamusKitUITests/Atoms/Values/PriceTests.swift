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

    @Test("A price is higher than another only by the digits it shows, and only in the same currency")
    func higher() throws {
        let exact = try Self.rupees("19.99")
        let throughDouble = Price(amount: Decimal(19.99 as Double), currencyCode: "INR")
        #expect(!exact.isHigher(than: throughDouble), "both show 19.99")
        #expect(!throughDouble.isHigher(than: exact))
        #expect(try Self.rupees("20").isHigher(than: throughDouble))
        #expect(try !throughDouble.isHigher(than: Self.rupees("20")))
        #expect(!Price(amount: 999, currencyCode: "USD").isHigher(than: exact), "another currency is never higher")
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

    /// `Decimal(0.57)` is 0.5699999999999998976: rounded down as it is, a badge given the literal 0.57 showed 56%.
    @Test("A fraction written as a floating-point literal shows the percent it was written as", arguments: [
        (0.57, "0.57"),
        (0.29, "0.29"),
        (0.07, "0.07"),
        (0.5, "0.5"),
        (0.01, "0.01"),
        (0.009, nil)
    ])
    func floatingPointLiteral(fraction: Double, shown: String?) throws {
        let shown = try shown.map { try #require(Decimal(string: $0)) }
        #expect(Price.shownDiscount(Decimal(fraction)) == shown)
    }

    @Test("A discount between prices written exactly is never lifted into the next percent, however large", arguments: [
        // 56.99999999% off: as close under 57% as two prices in paise of up to ₹10 crore can come.
        ("43000000.01", "100000000", "0.56"),
        // 98.99999999995% off, 5.0000000000025×10^-13 under 99%.
        ("2000000", "199999999.99", "0.98"),
        // 98.99999999999999% off, 10^-16 under 99%: closer than settling the fraction itself could tell from 99%.
        ("10000000000", "999999999999.99", "0.98")
    ])
    func exactSavingsKept(price: String, original: String, shown: String) throws {
        let saving = try Self.rupees(price).discountFraction(from: Self.rupees(original))
        #expect(saving == Decimal(string: shown))
    }

    /// `Decimal(2469.12)` and `Decimal(1234.56)` both carry a `Double`'s error; their exact fraction is a little under
    /// 50%.
    @Test("A discount between prices that came through a Double is the one they were written with", arguments: [
        (0.57, 1.0, "0.43"),
        (0.93, 1.0, "0.07"),
        (19.99, 39.98, "0.5"),
        (1234.56, 2469.12, "0.5")
    ])
    func discountFromDoubles(price: Double, original: Double, shown: String) {
        let price = Price(amount: Decimal(price), currencyCode: "USD")
        let original = Price(amount: Decimal(original), currencyCode: "USD")
        #expect(price.discountFraction(from: original) == Decimal(string: shown))
    }

    /// `Decimal(19.99)` is 19.98999999999999488. Rounded to 15 digits, `Decimal(864.73561236)` and
    /// `Decimal(0.000099574)` came out one unit off in their 15th digit.
    @Test("An amount that came through a Double settles to the digits it was written with", arguments: [
        (19.99, "19.99"),
        (0.57, "0.57"),
        (1234.56, "1234.56"),
        (123456789.57, "123456789.57"),
        (-19.99, "-19.99"),
        (864.73561236, "864.73561236"),
        (0.000099574, "0.000099574"),
        (0.1 + 0.2, "0.3")
    ])
    func settledFromDouble(amount: Double, settled: String) {
        #expect(Price.settled(Decimal(amount)) == Decimal(string: settled))
    }

    @Test("An amount written with up to 15 significant digits settles to itself", arguments: [
        "0", "0.995", "12.345", "-19.99", "0.0000001", "100", "1234567890123.45", "99999999999999.9", "999999999999999"
    ])
    func settledExact(amount: String) throws {
        let amount = try #require(Decimal(string: amount))
        #expect(Price.settled(amount) == amount)
    }

    @Test("An amount with more significant digits than a Double holds settles to 15", arguments: [
        ("1.23456789012345678", "1.23456789012346"),
        ("0.33333333333333333333", "0.333333333333333")
    ])
    func settledBeyondDouble(amount: String, settled: String) throws {
        #expect(Price.settled(try #require(Decimal(string: amount))) == Decimal(string: settled))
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
