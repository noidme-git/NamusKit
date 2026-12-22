import Foundation
import Testing
@testable import NamusKitUI

/// Numbers written as their format says, for the eye and for VoiceOver, in the reader's locale. The strings are the
/// system's own, as it writes them.
struct NumberFormatStyleTests {
    @Test("A number shows as its format says, in the reader's locale", arguments: [
        (NumberFormat.number, 2_000.0, "en_US", "2,000"),
        (.year, 2_015, "en_US", "2015"),
        (.year, 2_015, "hi_IN@numbers=deva", "२०१५"),
        (.year, 2_015.4, "en_US", "2015"),
        (.currency(code: "INR"), 500, "en_IN", "₹500"),
        (.currency(code: "INR"), 499.5, "en_IN", "₹499.50"),
        (.currency(code: "INR"), 100_000, "en_IN", "₹1,00,000"),
        (.currency(code: "INR"), 2_049.49, "en_IN", "₹2,049.49"),
        (.percent, 0.1, "en_US", "10%"),
        (.length(.centimeters, usage: .asProvided), 170, "en_US", "170 cm"),
        (.area(.squareFeet, usage: .asProvided), 1_200, "en_US", "1,200 sq ft"),
        (.unit(symbol: "MP"), 1_200, "en_US", "1,200 MP"),
        (.unit(symbol: "MP"), 1_200, "hi_IN@numbers=deva", "१,२०० MP")
    ])
    func shown(format: NumberFormat, value: Double, locale: String, written: String) {
        #expect(NumberFormat.Style(format).locale(Locale(identifier: locale)).format(value) == written)
    }

    /// VoiceOver read the form shown over the track, "₹1,000", where every price elsewhere reads "1,000 Indian rupees".
    @Test(
        "VoiceOver reads a number in words: money with its currency's name, lengths and areas with their units",
        arguments: [
            (NumberFormat.number, 2_000.0, "en_US", "2,000"),
            (.year, 2_015, "en_US", "2015"),
            (.currency(code: "INR"), 1_000, "en_IN", "1,000 Indian rupees"),
            (.currency(code: "INR"), 499.5, "en_IN", "499.50 Indian rupees"),
            (.currency(code: "USD"), 5, "en_US", "5 US dollars"),
            (.percent, 0.1, "en_US", "10%"),
            (.length(.centimeters, usage: .asProvided), 170, "en_US", "170 centimeters"),
            (.area(.squareFeet, usage: .asProvided), 1_200, "en_US", "1,200 square feet"),
            (.unit(symbol: "MP"), 48, "en_US", "48 MP")
        ]
    )
    func spoken(format: NumberFormat, value: Double, locale: String, spoken: String) {
        #expect(NumberFormat.Style(format).spoken.locale(Locale(identifier: locale)).format(value) == spoken)
    }

    @Test("The style writes in the locale it's given, as SwiftUI gives a Text's format the environment's")
    func locale() {
        let style = NumberFormat.Style(.number, locale: Locale(identifier: "en_US"))
        #expect(style.format(1_234.5) == "1,234.5")
        #expect(style.locale(Locale(identifier: "de_DE")).format(1_234.5) == "1.234,5")
    }

    @Test("A style decodes as it was encoded, as every format style may be", arguments: [
        NumberFormat.number, .year, .currency(code: "INR"), .percent, .length(.centimeters, usage: .personHeight),
        .area(.squareFeet), .unit(symbol: "MP")
    ])
    func coded(format: NumberFormat) throws {
        let style = NumberFormat.Style(format, locale: Locale(identifier: "en_IN")).spoken
        let decoded = try JSONDecoder().decode(NumberFormat.Style.self, from: JSONEncoder().encode(style))
        #expect(decoded == style)
        #expect(decoded.format(1_200) == style.format(1_200))
    }
}
