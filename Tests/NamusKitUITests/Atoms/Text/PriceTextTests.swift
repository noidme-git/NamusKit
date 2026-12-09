import Foundation
import Testing
@testable import NamusKitUI

struct PriceTextTests {
    static let india = Locale(identifier: "en_IN")
    static let unitedStates = Locale(identifier: "en_US")

    /// An amount, written as a decimal string so no `Double` rounds it, its currency, a locale, and what shows.
    struct ShownCase: CustomTestStringConvertible {
        var amount: String
        var currency: String
        var locale: Locale
        var shown: String

        var testDescription: String {
            "\(amount) \(currency) in \(locale.identifier) shows \(shown)"
        }
    }

    @Test("An amount shows in the locale's grouping and symbol, without minor units only when it's whole", arguments: [
        ShownCase(amount: "100000", currency: "INR", locale: india, shown: "₹1,00,000"),
        ShownCase(amount: "499.5", currency: "INR", locale: india, shown: "₹499.50"),
        ShownCase(amount: "499.05", currency: "INR", locale: india, shown: "₹499.05"),
        ShownCase(amount: "5", currency: "USD", locale: unitedStates, shown: "$5"),
        ShownCase(amount: "1250000", currency: "USD", locale: unitedStates, shown: "$1,250,000"),
        ShownCase(amount: "-50", currency: "INR", locale: india, shown: "-₹50"),
        ShownCase(amount: "1.5", currency: "KWD", locale: unitedStates, shown: "KWD\u{A0}1.500")
    ])
    func shown(testCase: ShownCase) throws {
        let price = Price(amount: try #require(Decimal(string: testCase.amount)), currencyCode: testCase.currency)
        #expect(price.amount.formatted(PriceFormat.shownStyle(for: price).locale(testCase.locale)) == testCase.shown)
    }

    /// The currency's style rounds to its minor units: ₹0.995 showed as "₹1.00", a unit price higher than the real
    /// one.
    @Test("An amount with more digits than the currency's minor units shows them all, never rounded", arguments: [
        ShownCase(amount: "0.995", currency: "INR", locale: india, shown: "₹0.995"),
        ShownCase(amount: "12.345", currency: "INR", locale: india, shown: "₹12.345"),
        ShownCase(amount: "0.125", currency: "USD", locale: unitedStates, shown: "$0.125"),
        ShownCase(amount: "499.5", currency: "JPY", locale: unitedStates, shown: "¥499.5"),
        ShownCase(amount: "1.2345", currency: "KWD", locale: unitedStates, shown: "KWD\u{A0}1.2345")
    ])
    func neverRounded(testCase: ShownCase) throws {
        try shown(testCase: testCase)
    }

    @Test("VoiceOver reads the currency's full name, singular for one", arguments: [
        ShownCase(amount: "5", currency: "USD", locale: unitedStates, shown: "5 US dollars"),
        ShownCase(amount: "1", currency: "USD", locale: unitedStates, shown: "1 US dollar"),
        ShownCase(amount: "499.5", currency: "INR", locale: india, shown: "499.50 Indian rupees"),
        ShownCase(amount: "0.995", currency: "INR", locale: india, shown: "0.995 Indian rupees")
    ])
    func spoken(testCase: ShownCase) throws {
        let price = Price(amount: try #require(Decimal(string: testCase.amount)), currencyCode: testCase.currency)
        #expect(price.amount.formatted(PriceFormat.spokenStyle(for: price).locale(testCase.locale)) == testCase.shown)
    }

    @Test("Only an amount of zero is free")
    func free() throws {
        #expect(PriceFormat.isFree(Price(amount: 0, currencyCode: "INR")))
        #expect(!PriceFormat.isFree(Price(amount: try #require(Decimal(string: "0.01")), currencyCode: "INR")))
        #expect(!PriceFormat.isFree(Price(amount: -1, currencyCode: "INR")))
    }

    @Test("An amount needs the digits after the point it has, without trailing zeros", arguments: [
        ("499", 0),
        ("499.00", 0),
        ("0", 0),
        ("-12", 0),
        ("1000000", 0),
        ("499.5", 1),
        ("499.50", 1),
        ("0.995", 3),
        ("0.001", 3),
        ("-0.5", 1)
    ])
    func fractionDigits(amount: String, digits: Int) throws {
        #expect(PriceFormat.fractionDigits(of: try #require(Decimal(string: amount))) == digits)
    }

    @Test("A currency's minor units come from the system's currency data", arguments: [
        ("INR", 2),
        ("USD", 2),
        ("JPY", 0),
        ("KWD", 3)
    ])
    func minorUnits(currency: String, digits: Int) {
        #expect(PriceFormat.minorUnits(of: currency) == digits)
    }

    @Test("A regular price is drawn as a price, a prominent one as a title")
    func emphasis() {
        #expect(PriceText.Emphasis.regular.role == .price)
        #expect(PriceText.Emphasis.prominent.role == .title)
    }
}
