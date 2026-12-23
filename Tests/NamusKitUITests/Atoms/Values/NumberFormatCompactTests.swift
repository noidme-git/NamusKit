import Foundation
import Testing
@testable import NamusKitUI

/// A money range on a filter's quick chip or token, in the locale's compact form with the currency's symbol once
/// (owner item 39): on the first end where the locale writes the symbol before the number, on the last where it
/// writes it after. Each end is compared with Foundation's own compact output in that locale, never with spacing
/// written here.
struct NumberFormatCompactTests {
    /// A locale, its currency, and whether it writes the currency's symbol after the number.
    struct Place: Sendable, CustomTestStringConvertible {
        let identifier: String
        let currencyCode: String
        let writesSymbolAfter: Bool

        var testDescription: String {
            identifier
        }

        var locale: Locale {
            Locale(identifier: identifier)
        }

        /// Foundation's compact form of an amount of money, with its symbol.
        func money(_ value: Double) -> String {
            FloatingPointFormatStyle<Double>.Currency(code: currencyCode, locale: locale)
                .notation(.compactName)
                .format(value)
        }

        /// Foundation's compact form of a plain number, as an end without the symbol reads.
        func number(_ value: Double) -> String {
            FloatingPointFormatStyle<Double>(locale: locale).notation(.compactName).format(value)
        }

        /// The kit's `end` of a range of this currency, in this locale.
        func end(_ end: NumberFormat.CompactMoneyStyle.End) -> NumberFormat.CompactMoneyStyle {
            NumberFormat.CompactMoneyStyle(currencyCode: currencyCode, end: end).locale(locale)
        }
    }

    static let places = [
        Place(identifier: "en_IN", currencyCode: "INR", writesSymbolAfter: false),
        Place(identifier: "hi_IN", currencyCode: "INR", writesSymbolAfter: false),
        Place(identifier: "en_US", currencyCode: "USD", writesSymbolAfter: false),
        Place(identifier: "fr_FR", currencyCode: "EUR", writesSymbolAfter: true)
    ]

    /// A range of a lakh to three lakh rupees read "₹1,00,000 – ₹3,00,000" on a chip: wider than the chip should be.
    @Test("Each end reads as Foundation's compact form; only the end the locale puts the symbol on carries it",
          arguments: places)
    func ends(place: Place) {
        let lower = place.end(.lower).format(100_000)
        let upper = place.end(.upper).format(300_000)
        if place.writesSymbolAfter {
            #expect(lower == place.number(100_000))
            #expect(upper == place.money(300_000))
        } else {
            #expect(lower == place.money(100_000))
            #expect(upper == place.number(300_000))
        }
    }

    @Test("Thousands read compact too, and an end too small to compact reads in full", arguments: places)
    func sizes(place: Place) {
        let symbolEnd: NumberFormat.CompactMoneyStyle.End = place.writesSymbolAfter ? .upper : .lower
        let bareEnd: NumberFormat.CompactMoneyStyle.End = place.writesSymbolAfter ? .lower : .upper
        for value in [500.0, 2_000, 25_000, 1_50_000, 2_00_00_000] {
            #expect(place.end(symbolEnd).format(value) == place.money(value))
            #expect(place.end(bareEnd).format(value) == place.number(value))
        }
    }

    @Test("In the United States a range of a thousand to three thousand dollars reads $1K and 3K")
    func dollars() {
        let place = Self.places[2]
        #expect(place.end(.lower).format(1_000) == "$1K")
        #expect(place.end(.upper).format(3_000) == "3K")
    }
}
