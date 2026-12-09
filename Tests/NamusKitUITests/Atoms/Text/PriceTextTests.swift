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
        ShownCase(amount: "-50", currency: "INR", locale: india, shown: "-₹50")
    ])
    func shown(testCase: ShownCase) throws {
        let price = Price(amount: try #require(Decimal(string: testCase.amount)), currencyCode: testCase.currency)
        #expect(price.amount.formatted(PriceFormat.shownStyle(for: price).locale(testCase.locale)) == testCase.shown)
    }

    @Test("VoiceOver reads the currency's full name, singular for one", arguments: [
        ShownCase(amount: "5", currency: "USD", locale: unitedStates, shown: "5 US dollars"),
        ShownCase(amount: "1", currency: "USD", locale: unitedStates, shown: "1 US dollar"),
        ShownCase(amount: "499.5", currency: "INR", locale: india, shown: "499.50 Indian rupees")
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

    @Test("An amount is whole only when it has no fractional part", arguments: [
        ("499", true),
        ("499.00", true),
        ("0", true),
        ("-12", true),
        ("499.5", false),
        ("0.001", false),
        ("-0.5", false)
    ])
    func whole(amount: String, isWhole: Bool) throws {
        #expect(PriceFormat.isWhole(try #require(Decimal(string: amount))) == isWhole)
    }

    @Test("A regular price is drawn as a price, a prominent one as a title")
    func emphasis() {
        #expect(PriceText.Emphasis.regular.role == .price)
        #expect(PriceText.Emphasis.prominent.role == .title)
    }
}
