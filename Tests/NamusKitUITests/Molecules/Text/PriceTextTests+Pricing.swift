import Foundation
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A price text given a ``Pricing``: a range and a price per period, shown in the locale's currency format and digits,
/// and read in the kit's words.
extension PriceTextTests {
    /// Hindi in India, in the digits the locale writes by default.
    static let hindi = Locale(identifier: "hi_IN")
    /// Hindi in India, in Devanagari digits.
    static let hindiDigits = Locale(identifier: "hi_IN@numbers=deva")

    /// `amount` rupees.
    static func rupees(_ amount: Decimal) -> Price {
        Price(amount: amount, currencyCode: "INR")
    }

    /// A repair priced from ₹500 to ₹800, once or per `period`.
    static func repair(per period: Pricing.Period? = nil) throws -> Pricing {
        try #require(Pricing(price: rupees(500), highestPrice: rupees(800), period: period))
    }

    @Test("A range shows its two ends with the range's dash between them, lowest first")
    @MainActor
    func pricingRange() throws {
        #expect(PriceFormat.pricingText(try Self.repair()).words(in: Self.india) == "₹500 – ₹800")
        let dollars = Pricing(
            price: Price(amount: 800, currencyCode: "USD"),
            highestPrice: Price(amount: 500, currencyCode: "USD")
        )
        let shown = try #require(dollars.map(PriceFormat.pricingText))
        #expect(shown.words(in: Self.unitedStates) == "$500 – $800")
    }

    @Test("A price per period shows the period after the amount, or after a range's highest end")
    @MainActor
    func pricingPeriod() throws {
        let rent = Pricing(amount: 15_000, currencyCode: "INR", period: .month)
        #expect(PriceFormat.pricingText(rent).words(in: Self.india) == "₹15,000/month")
        #expect(PriceFormat.pricingText(try Self.repair(per: .month)).words(in: Self.india) == "₹500 – ₹800/month")
        let shown = Pricing.Period.allCases.map { period in
            PriceFormat.pricingText(Pricing(amount: 25, currencyCode: "USD", period: period))
                .words(in: Self.unitedStates)
        }
        #expect(shown == ["$25/hour", "$25/day", "$25/week", "$25/month", "$25/year"])
        let none = Pricing(amount: 0, currencyCode: "INR", period: .month)
        #expect(PriceFormat.pricingText(none).words(in: Self.india) == "₹0/month", "an amount, never Free")
    }

    @Test(
        "Each end is written in the locale's own currency format, in its digits",
        arguments: [india, hindi, hindiDigits, unitedStates]
    )
    @MainActor
    func pricingInLocale(locale: Locale) throws {
        let shown = PriceFormat.pricingText(try Self.repair(per: .month)).words(in: locale)
        for amount: Decimal in [500, 800] {
            let written = amount.formatted(.currency(code: "INR").precision(.fractionLength(0)).locale(locale))
            #expect(shown.contains(written), "\(written) in \(shown)")
        }
        let lakhs = try #require(Pricing(price: Self.rupees(150_000), highestPrice: Self.rupees(250_000)))
        let range = PriceFormat.pricingText(lakhs).words(in: locale)
        for amount: Decimal in [150_000, 250_000] {
            let written = amount.formatted(.currency(code: "INR").precision(.fractionLength(0)).locale(locale))
            #expect(range.contains(written), "\(written) in \(range)")
        }
    }

    @Test("VoiceOver reads a range, a period and both in the kit's words, each amount with its currency's name")
    func pricingReading() throws {
        #expect(
            PriceFormat.pricingAccessibility(try Self.repair()).englishLabel
                == "From 500 Indian rupees to 800 Indian rupees"
        )
        let rent = Pricing(amount: 15_000, currencyCode: "INR", period: .month)
        #expect(PriceFormat.pricingAccessibility(rent).englishLabel == "15,000 Indian rupees a month")
        #expect(
            PriceFormat.pricingAccessibility(try Self.repair(per: .month)).englishLabel
                == "From 500 Indian rupees to 800 Indian rupees a month"
        )
        let read = Pricing.Period.allCases.map { period in
            PriceFormat.pricingAccessibility(Pricing(amount: 1, currencyCode: "USD", period: period))
                .label.words?.string(in: Self.unitedStates)
        }
        #expect(read == [
            "1 US dollar an hour", "1 US dollar a day", "1 US dollar a week", "1 US dollar a month",
            "1 US dollar a year"
        ])
    }

    @Test("VoiceOver reads each amount in the locale's own words for its currency", arguments: [india, hindi])
    func pricingReadingInLocale(locale: Locale) throws {
        let reading = try #require(PriceFormat.pricingAccessibility(try Self.repair(per: .week)).label.words)
        let read = try #require(reading.string(in: locale))
        for amount: Decimal in [500, 800] {
            let spoken = amount.formatted(
                .currency(code: "INR").precision(.fractionLength(0)).presentation(.fullName).locale(locale)
            )
            #expect(read.contains(spoken), "\(spoken) in \(read)")
        }
    }

    @Test("One price paid once shows and reads as the price does")
    @MainActor
    func pricingSingle() {
        let price = Self.rupees(499)
        #expect(PriceFormat.pricingText(Pricing(price)).words(in: Self.india) == "₹499")
        #expect(PriceFormat.pricingAccessibility(Pricing(price)) == PriceFormat.amountAccessibility(price))
        let drawn = AppliedAccessibilityReading.values(in: PriceText(Pricing(price)))
        #expect(drawn == AppliedAccessibilityReading.values(in: PriceText(price)))
        let free = AppliedAccessibilityReading.values(in: PriceText(Pricing(Self.rupees(0))))
        #expect(free == AppliedAccessibilityReading.values(in: PriceText(Self.rupees(0))), "a zero reads Free")
    }

    @Test("Drawn, a price text given a range per period applies its reading, as one element")
    @MainActor
    func pricingDrawn() throws {
        let pricing = try Self.repair(per: .month)
        let applied = AppliedAccessibilityReading.values(in: PriceText(pricing, emphasis: .prominent))
        #expect(applied == [PriceFormat.pricingAccessibility(pricing), PriceText.accessibility])
    }
}
