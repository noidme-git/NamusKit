import Foundation
import SwiftUI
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
        #expect(Self.shown(price, in: testCase.locale) == testCase.shown)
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

    /// An amount written as a floating-point literal, so it passes through a `Double`, its currency, a locale, and
    /// what shows.
    struct DoubleCase: CustomTestStringConvertible {
        var amount: Double
        var currency: String
        var locale: Locale
        var shown: String

        var testDescription: String {
            "\(amount) \(currency) through a Double in \(locale.identifier) shows \(shown)"
        }
    }

    /// `Decimal(19.99)` is 19.98999999999999488: shown with every digit it has, it read "$19.98999999999999488".
    @Test("An amount that came through a Double shows the digits it was written with", arguments: [
        DoubleCase(amount: 19.99, currency: "USD", locale: unitedStates, shown: "$19.99"),
        DoubleCase(amount: 0.57, currency: "INR", locale: india, shown: "₹0.57"),
        DoubleCase(amount: 1234.56, currency: "USD", locale: unitedStates, shown: "$1,234.56"),
        DoubleCase(amount: 123456789.57, currency: "USD", locale: unitedStates, shown: "$123,456,789.57"),
        DoubleCase(amount: 864.73561236, currency: "INR", locale: india, shown: "₹864.73561236")
    ])
    func shownFromDouble(testCase: DoubleCase) {
        let price = Price(amount: Decimal(testCase.amount), currencyCode: testCase.currency)
        #expect(Self.shown(price, in: testCase.locale) == testCase.shown)
    }

    @Test("VoiceOver reads the currency's full name, singular for one", arguments: [
        ShownCase(amount: "5", currency: "USD", locale: unitedStates, shown: "5 US dollars"),
        ShownCase(amount: "1", currency: "USD", locale: unitedStates, shown: "1 US dollar"),
        ShownCase(amount: "499.5", currency: "INR", locale: india, shown: "499.50 Indian rupees"),
        ShownCase(amount: "0.995", currency: "INR", locale: india, shown: "0.995 Indian rupees")
    ])
    func spoken(testCase: ShownCase) throws {
        let price = Price(amount: try #require(Decimal(string: testCase.amount)), currencyCode: testCase.currency)
        #expect(Self.spoken(price, in: testCase.locale) == testCase.shown)
    }

    @Test("VoiceOver reads an amount that came through a Double as it was written")
    func spokenFromDouble() {
        let price = Price(amount: Decimal(19.99), currencyCode: "USD")
        #expect(Self.spoken(price, in: Self.unitedStates) == "19.99 US dollars")
    }

    @Test("VoiceOver reads a range of prices in the kit's range words, each end as every price is read")
    func rangeReading() {
        let (lowest, highest) = (Price(amount: 499, currencyCode: "INR"), Price(amount: 899, currencyCode: "INR"))
        let reading = PriceFormat.rangeAccessibility(from: lowest, to: highest)
        #expect(reading.englishLabel == "From 499 Indian rupees to 899 Indian rupees")
        let words = KitWords.spokenRange(
            PriceFormat.shownAmount(of: lowest),
            format: PriceFormat.spokenStyle(for: lowest),
            PriceFormat.shownAmount(of: highest),
            format: PriceFormat.spokenStyle(for: highest)
        )
        #expect(reading == ViewAccessibility(label: .words(.kit(words))))
    }

    @Test("Only an amount of zero is free")
    func free() throws {
        #expect(PriceFormat.showsFree(Price(amount: 0, currencyCode: "INR"), zero: .free))
        let cent = Price(amount: try #require(Decimal(string: "0.01")), currencyCode: "INR")
        #expect(!PriceFormat.showsFree(cent, zero: .free))
        #expect(!PriceFormat.showsFree(Price(amount: -1, currencyCode: "INR"), zero: .free))
    }

    /// A balance or a fee line of zero read "Free", which is wrong there.
    @Test("An app can show a zero as the amount, not as free")
    func zeroAsAmount() {
        let zero = Price(amount: 0, currencyCode: "INR")
        #expect(!PriceFormat.showsFree(zero, zero: .amount))
        #expect(Self.shown(zero, in: Locale(identifier: "en_IN")) == "₹0")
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

    @Test("A price has no minor units when whole, else its currency's and any more digits it has", arguments: [
        ("2000", "INR", 0),
        ("2000.00", "INR", 0),
        ("499.5", "INR", 2),
        ("0.995", "INR", 3),
        ("499.5", "JPY", 1),
        ("1.5", "KWD", 3)
    ])
    func fractionLength(amount: String, currency: String, length: Int) throws {
        let price = Price(amount: try #require(Decimal(string: amount)), currencyCode: currency)
        #expect(PriceFormat.fractionLength(of: price) == length)
    }

    @Test("A price that came through a Double is written with the digits it was written with")
    func fractionLengthFromDouble() {
        #expect(PriceFormat.fractionLength(of: Price(amount: Decimal(19.99), currencyCode: "USD")) == 2)
        #expect(PriceFormat.fractionLength(of: Price(amount: Decimal(864.73561236), currencyCode: "INR")) == 8)
    }

    @Test("A currency's minor units come from the system's currency data", arguments: [
        ("INR", 2),
        ("USD", 2),
        ("JPY", 0),
        ("KWD", 3)
    ])
    func minorUnits(currency: String, digits: Int) {
        #expect(PriceFormat.minorUnits(of: currency) == digits)
        #expect(PriceFormat.minorUnits(of: currency.lowercased()) == digits)
    }

    @Test("A code the system doesn't list is written with 2 minor units")
    func unlistedCurrency() {
        #expect(PriceFormat.minorUnits(of: "QQQ") == PriceFormat.defaultMinorUnits)
        #expect(PriceFormat.defaultMinorUnits == 2)
    }

    @Test("A regular price is drawn as a price, a prominent one as a title")
    func emphasis() {
        #expect(PriceText.Emphasis.regular.role == .price)
        #expect(PriceText.Emphasis.prominent.role == .title)
    }

    /// `price` as the views show it in `locale`: the amount they format, in the style they format it in.
    static func shown(_ price: Price, in locale: Locale) -> String {
        PriceFormat.shownAmount(of: price).formatted(PriceFormat.shownStyle(for: price).locale(locale))
    }

    /// `price` as VoiceOver reads it in `locale`.
    static func spoken(_ price: Price, in locale: Locale) -> String {
        PriceFormat.shownAmount(of: price).formatted(PriceFormat.spokenStyle(for: price).locale(locale))
    }
}

@MainActor
struct PriceTextAccessibilityTests {
    @Test("VoiceOver reads a price as one element: the amount with its currency in words, then the unit price")
    func reading() {
        let price = Price(amount: Decimal(49_950) / 100, currencyCode: "INR")
        let english = Locale(identifier: "en_IN")
        #expect(PriceFormat.amountAccessibility(price).englishLabel == PriceTextTests.spoken(price, in: english))
        let unit = PriceText.UnitPrice(Price(amount: 99, currencyCode: "INR"), per: Text(verbatim: "100 g"))
        let unitWords = PriceTextTests.spoken(unit.price, in: english)
        #expect(PriceFormat.unitPriceAccessibility(unit).spokenGivenLabel == "\(unitWords) per 100 g")
        #expect(PriceText.accessibility == ViewAccessibility(element: .combined))
    }
}
