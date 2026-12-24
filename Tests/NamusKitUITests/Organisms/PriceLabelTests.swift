import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct PriceLabelTests {
    static func rupees(_ amount: Decimal) -> Price {
        Price(amount: amount, currencyCode: "INR")
    }

    @Test("It strikes through only a higher original price in the same currency, with the discount from it")
    func look() {
        let discounted = PriceLabelLook(pricing: Pricing(Self.rupees(499)), original: Self.rupees(999))
        #expect(discounted.shownOriginal == Self.rupees(999))
        #expect(discounted.discount != nil)
        let same = PriceLabelLook(pricing: Pricing(Self.rupees(499)), original: Self.rupees(499))
        #expect(same.shownOriginal == nil)
        #expect(same.discount == nil)
        let lower = PriceLabelLook(pricing: Pricing(Self.rupees(499)), original: Self.rupees(299))
        #expect(lower.shownOriginal == nil)
        let dollars = Price(amount: 999, currencyCode: "USD")
        let otherCurrency = PriceLabelLook(pricing: Pricing(Self.rupees(499)), original: dollars)
        #expect(otherCurrency.shownOriginal == nil)
        #expect(otherCurrency.discount == nil)
        let plain = PriceLabelLook(pricing: Pricing(Self.rupees(499)), original: nil)
        #expect(plain.shownOriginal == nil && plain.discount == nil)
    }

    /// `Decimal(19.99)` is 19.98999999999999488: beside the same price written exactly, both lines read ₹19.99, and the
    /// label struck one of them through as the price before a deal, with no discount between them.
    @Test("A price that came through a Double is no lower than the same price written exactly: nothing is struck")
    func priceThroughDouble() throws {
        let exact = Self.rupees(try #require(Decimal(string: "19.99")))
        let throughDouble = Self.rupees(Decimal(19.99 as Double))
        try #require(throughDouble.amount < exact.amount, "the Double brings its error")
        let same = PriceLabelLook(pricing: Pricing(throughDouble), original: exact)
        #expect(same.shownOriginal == nil)
        #expect(same.discount == nil)
        #expect(same.amountTone(.deal, dealTone: .accent) == nil, "nor drawn as a deal")
        let higher = Self.rupees(Decimal(24.99 as Double))
        let deal = PriceLabelLook(pricing: Pricing(throughDouble), original: higher)
        #expect(deal.shownOriginal == higher)
        #expect(deal.discount == Decimal(string: "0.2"))
    }

    @Test("VoiceOver reads it as one element, its parts in order; one that can't be bought adds Unavailable")
    func words() {
        let available = PriceLabel.accessibility(isAvailable: true)
        #expect(available.element == .combined)
        #expect(available.value == nil)
        let unavailable = AccessibilityWords(PriceLabel.accessibility(isAvailable: false))
        #expect(unavailable.value == "Unavailable")
        #expect(unavailable.label == nil, "the parts' own words, combined")
        let drawn = AppliedAccessibilityReading.values(in: PriceLabel(Self.rupees(499), original: Self.rupees(999)))
        #expect(drawn.contains(available))
        let words = drawn.map(AccessibilityWords.init)
        #expect(words.contains { $0.label == "50 percent off" })
    }

    @Test("One that can't be bought writes Unavailable under it, not only dims it, and VoiceOver hears the word once")
    func unavailableIsWritten() throws {
        #expect(BuiltStrings.string(KitWords.unavailable, in: Locale(identifier: "en_IN")) == "Unavailable")
        let available = try #require(OffscreenDrawing.image(of: PriceLabel(Self.rupees(499)).theme(.solid)))
        let unavailable = try #require(
            OffscreenDrawing.image(of: PriceLabel(Self.rupees(499), isAvailable: false).theme(.solid))
        )
        #expect(unavailable.height > available.height, "a line of words under the price")
        // The written word is hidden from VoiceOver, which hears it as the label's value instead.
        let hidden = { (view: PriceLabel) in
            AppliedAccessibilityReading.values(in: view).filter { $0 == .hidden }.count
        }
        #expect(hidden(PriceLabel(Self.rupees(499), isAvailable: false)) == hidden(PriceLabel(Self.rupees(499))) + 1)
    }

    @Test(
        "Its caption hangs from the leading edge under the prices, left or right by direction, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let label = PriceLabel(
            Self.rupees(499),
            original: Self.rupees(999),
            caption: ComponentDirection.probe(ComponentDirection.red)
        )
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: label,
            family: family,
            direction: direction
        )
    }

    @Test(
        "A caption in each script wraps whole under the prices on a narrow phone, and the prices draw in its digits",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { caption in
            PriceLabel(Self.rupees(499), original: Self.rupees(999), caption: caption)
        }
        try ComponentScripts.expectNativeDigits(
            PriceLabel(Self.rupees(777), original: Self.rupees(1_777), emphasis: .prominent),
            sample: sample,
            textSize: textSize
        )
    }

    // MARK: How it's priced

    /// The English words of what `label`'s views give VoiceOver, inner views first.
    static func words(_ label: some View) -> [AccessibilityWords] {
        AppliedAccessibilityReading.values(in: label).map(AccessibilityWords.init)
    }

    /// A range of rupees from `first` to `second`, as the app gives the two ends.
    static func range(_ first: Decimal, _ second: Decimal, per period: Pricing.Period? = nil) throws -> Pricing {
        try #require(Pricing(price: rupees(first), highestPrice: rupees(second), period: period))
    }

    @Test("A range is read from its lowest end to its highest, whichever order the app gave them in, as one element")
    func pricingRange() throws {
        let reading = "From 499 Indian rupees to 899 Indian rupees"
        #expect(Self.words(PriceLabel(try Self.range(499, 899))).contains { $0.label == reading })
        #expect(Self.words(PriceLabel(try Self.range(899, 499))).contains { $0.label == reading })
        let drawn = AppliedAccessibilityReading.values(in: PriceLabel(try Self.range(499, 899)))
        #expect(drawn.contains(PriceLabel.accessibility(isAvailable: true)), "one element, as a single price")
    }

    @Test("A range whose ends are the same price is that one price, and two currencies never make a range")
    func pricingRangeEnds() throws {
        let same = Self.words(PriceLabel(try Self.range(499, 499)))
        #expect(same.contains { $0.label == "499 Indian rupees" })
        #expect(!same.contains { $0.label?.hasPrefix("From") == true })
        let dollars = Price(amount: 5, currencyCode: "USD")
        #expect(Pricing(price: Self.rupees(499), highestPrice: dollars) == nil, "so no label can draw one")
    }

    @Test("A price per period, and a range per period, are read with the period after the amounts")
    func pricingPeriod() throws {
        let rent = Self.words(PriceLabel(Pricing(amount: 15_000, currencyCode: "INR", period: .month)))
        #expect(rent.contains { $0.label == "15,000 Indian rupees a month" })
        let repair = Self.words(PriceLabel(try Self.range(500, 800, per: .hour)))
        #expect(repair.contains { $0.label == "From 500 Indian rupees to 800 Indian rupees an hour" })
    }

    @Test("A range from zero, or zero per period, is an amount, never Free; one price paid once reads as a price does")
    func pricingZero() throws {
        let range = Self.words(PriceLabel(try Self.range(0, 899)))
        #expect(range.contains { $0.label == "From 0 Indian rupees to 899 Indian rupees" })
        let monthly = Self.words(PriceLabel(Pricing(amount: 0, currencyCode: "INR", period: .month)))
        #expect(monthly.contains { $0.label == "0 Indian rupees a month" })
        let once = Self.words(PriceLabel(Pricing(Self.rupees(0))))
        #expect(once == Self.words(PriceLabel(Self.rupees(0))), "Free, as the price alone reads")
    }

    @Test("Only one price paid once shows the price it sold at before and the discount from it")
    func pricingOriginal() throws {
        let original = Self.rupees(999)
        let single = PriceLabelLook(pricing: Pricing(Self.rupees(499)), original: original)
        #expect(single.shownOriginal == original)
        #expect(single.discount == Decimal(string: "0.5"))
        for pricing in [try Self.range(499, 899), Pricing(amount: 499, currencyCode: "INR", period: .month)] {
            let look = PriceLabelLook(pricing: pricing, original: original)
            #expect(look.shownOriginal == nil && look.discount == nil, "\(pricing)")
            #expect(look.amountTone(.deal, dealTone: .accent) == nil, "never drawn as a deal")
        }
    }

    @Test("A range or a price per period that can't be bought adds Unavailable, as one price does")
    func pricingUnavailable() throws {
        let drawn = AppliedAccessibilityReading.values(in: PriceLabel(try Self.range(499, 899), isAvailable: false))
        #expect(drawn.contains(PriceLabel.accessibility(isAvailable: false)))
    }

    @Test("Its spacing, discount tone and caption role come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = PriceLabelMetrics(PriceLabelTokens(), in: theme)
        #expect(standard.spacing == theme.spacing.xSmall)
        #expect(standard.discountTone == .success)
        #expect(standard.captionRole == .caption)
        let custom = PriceLabelMetrics(PriceLabelTokens(discountTone: .danger, captionRole: .secondary), in: theme)
        #expect(custom.discountTone == .danger)
        #expect(custom.captionRole == .secondary)
    }
}
