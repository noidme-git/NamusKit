import SwiftUI
import Testing
@testable import NamusKitUI

/// A price label's range of prices, its second price for some buyers, and its deal tone.
@MainActor
struct PriceLabelDealTests {
    static func rupees(_ amount: Decimal) -> Price {
        Price(amount: amount, currencyCode: "INR")
    }

    /// "₹449 for members": a second price with the app's words after it, written as they are.
    static let members = PriceLabel.SecondPrice(rupees(449), caption: Text(verbatim: "for members"))

    /// The English words of what `label`'s views give VoiceOver, inner views first.
    static func words(_ label: some View) -> [AccessibilityWords] {
        AppliedAccessibilityReading.values(in: label).map(AccessibilityWords.init)
    }

    // MARK: A range

    @Test("A range shows its two ends with the kit's dash between them, each in the locale's grouping and symbol")
    func rangeShown() {
        #expect(PriceFormat.rangeText(from: Self.rupees(499), to: Self.rupees(899)).spokenWords == "₹499 – ₹899")
        let lakhs = PriceFormat.rangeText(from: Self.rupees(99_999), to: Self.rupees(1_49_999))
        #expect(lakhs.spokenWords == "₹99,999 – ₹1,49,999")
    }

    @Test("VoiceOver reads a range from its lowest end to its highest, whichever order the app gave them in")
    func rangeWords() {
        let reading = "From 499 Indian rupees to 899 Indian rupees"
        #expect(Self.words(PriceLabel(from: Self.rupees(499), to: Self.rupees(899))).contains { $0.label == reading })
        #expect(Self.words(PriceLabel(from: Self.rupees(899), to: Self.rupees(499))).contains { $0.label == reading })
        let drawn = AppliedAccessibilityReading.values(in: PriceLabel(from: Self.rupees(499), to: Self.rupees(899)))
        #expect(drawn.contains(PriceLabel.accessibility(isAvailable: true)), "one element, as a single price")
    }

    @Test("A range whose ends are the same price is that one price; two currencies are shown as given, unordered")
    func rangeEnds() {
        let same = Self.words(PriceLabel(from: Self.rupees(499), to: Self.rupees(499)))
        #expect(same.contains { $0.label == "499 Indian rupees" })
        #expect(!same.contains { $0.label?.hasPrefix("From") == true })
        let dollars = Price(amount: 5, currencyCode: "USD")
        let mixed = Self.words(PriceLabel(from: Self.rupees(499), to: dollars))
        #expect(mixed.contains { $0.label == "From 499 Indian rupees to 5 US dollars" })
    }

    @Test("A range of zero to an amount shows the amount, never Free: no price in it costs nothing")
    func rangeFromZero() {
        let words = Self.words(PriceLabel(from: Self.rupees(0), to: Self.rupees(899)))
        #expect(words.contains { $0.label == "From 0 Indian rupees to 899 Indian rupees" })
    }

    @Test("A range that can't be bought adds Unavailable, as a single price does")
    func rangeUnavailable() {
        let drawn = AppliedAccessibilityReading.values(
            in: PriceLabel(from: Self.rupees(499), to: Self.rupees(899), isAvailable: false)
        )
        #expect(drawn.contains(PriceLabel.accessibility(isAvailable: false)))
    }

    @Test(
        "A range draws in each script's digits, at the default size and the largest, without leaving its frame",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func rangeScripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectNativeDigits(
            PriceLabel(from: Self.rupees(777), to: Self.rupees(1_777), emphasis: .prominent),
            sample: sample,
            textSize: textSize
        )
    }

    // MARK: A second price

    @Test("A second price is read after the prices and their discount, then the app's words for it")
    func secondPriceWords() throws {
        let words = Self.words(
            PriceLabel(Self.rupees(499), original: Self.rupees(999), secondPrice: Self.members)
        )
        let discount = try #require(words.firstIndex { $0.label == "50 percent off" })
        let second = try #require(words.firstIndex { $0.label == "449 Indian rupees" })
        #expect(second > discount, "the second line is read after the first")
    }

    @Test("A second price takes a line of its own under the prices")
    func secondPriceLine() throws {
        let plain = try #require(OffscreenDrawing.image(of: PriceLabel(Self.rupees(499)).theme(.solid)))
        let second = try #require(
            OffscreenDrawing.image(of: PriceLabel(Self.rupees(499), secondPrice: Self.members).theme(.solid))
        )
        #expect(second.height > plain.height, "a line under the price")
    }

    @Test(
        "A second price's words hang from the leading edge, left or right by direction, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func secondPriceDirection(family: Theme.Family, direction: LayoutDirection) throws {
        let label = PriceLabel(
            Self.rupees(499),
            original: Self.rupees(999),
            secondPrice: PriceLabel.SecondPrice(
                Self.rupees(449),
                caption: ComponentDirection.probe(ComponentDirection.red)
            )
        )
        .frame(width: 320, alignment: .leading)
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: label,
            family: family,
            direction: direction
        )
    }

    @Test(
        "A second price's words in each script wrap whole on a narrow phone",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func secondPriceScripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { caption in
            PriceLabel(Self.rupees(499), secondPrice: PriceLabel.SecondPrice(Self.rupees(449), caption: caption))
        }
    }

    // MARK: The deal tone

    /// Whether `label`, drawn in the solid theme, light, shows the accent's text colour anywhere.
    static func showsAccent(_ label: some View) throws -> Bool {
        let accent = Theme.solid.palette(for: .light).accent.text
        let pixels = try ComponentDirection.draw(label, in: .solid, direction: .leftToRight)
        return !pixels.rows(showing: accent).isEmpty
    }

    @Test("In the deal tone, a price beside the one it sold at before is drawn in the accent")
    func dealTone() throws {
        let deal = PriceLabel(Self.rupees(499), original: Self.rupees(999), emphasis: .prominent).priceTone(.deal)
        #expect(try Self.showsAccent(deal))
    }

    @Test("Without the deal tone, or without a higher price it sold at, the price keeps its usual colour")
    func dealToneNeedsAReference() throws {
        let usual = PriceLabel(Self.rupees(499), original: Self.rupees(999), emphasis: .prominent)
        #expect(try !Self.showsAccent(usual), "today's look is unchanged")
        let alone = PriceLabel(Self.rupees(499), emphasis: .prominent).priceTone(.deal)
        #expect(try !Self.showsAccent(alone), "no price to compare: not shown as a deal")
        let higher = PriceLabel(Self.rupees(499), original: Self.rupees(299), emphasis: .prominent).priceTone(.deal)
        #expect(try !Self.showsAccent(higher), "a lower price before isn't a deal")
        let range = PriceLabel(from: Self.rupees(499), to: Self.rupees(899), emphasis: .prominent).priceTone(.deal)
        #expect(try !Self.showsAccent(range), "a range has no price it sold at")
    }

    @Test("The deal is never told by colour alone: the struck price and the discount still say it, to VoiceOver too")
    func dealToneIsNotColourAlone() {
        let words = Self.words(PriceLabel(Self.rupees(499), original: Self.rupees(999)).priceTone(.deal))
        #expect(words.contains { $0.label == "50 percent off" })
        #expect(words.contains { $0.label == "Original price 999 Indian rupees" })
    }

    @Test("The deal's tone comes from the label's tokens: the accent unless a part of the app sets another")
    func dealToneTokens() throws {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        #expect(PriceLabelMetrics(PriceLabelTokens(), in: theme).dealTone == .accent)
        #expect(PriceLabelMetrics(PriceLabelTokens(dealTone: .warning), in: theme).dealTone == .warning)
        let warning = Theme.solid.palette(for: .light).warning.text
        let toned = PriceLabel(Self.rupees(499), original: Self.rupees(999), emphasis: .prominent)
            .priceTone(.deal)
            .componentTokens(\.priceLabel, PriceLabelTokens(dealTone: .warning))
        let pixels = try ComponentDirection.draw(toned, in: .solid, direction: .leftToRight)
        #expect(!pixels.rows(showing: warning).isEmpty)
    }
}
