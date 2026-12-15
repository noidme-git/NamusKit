import SwiftUI
import Testing
@testable import NamusKitUI

/// The molecules that write numbers, a price with its unit price, a price struck through, a countdown, a code in
/// groups and the value inside a ring, drawn in Hindi, Tamil and Telugu, and with the digits those languages write
/// in, at the default text size and the largest: their numbers are drawn in the script's own digits, except a code's,
/// which stays as it's given; their parts sit side by side, or one under the other at accessibility sizes; and what
/// they draw stays inside their frame. See ``ScriptRenderingTests`` for the checks the script tests share.
///
/// A price, a struck price, a countdown and a code are text, whose frame is its lines' box, so each is drawn inside the
/// room the kit's views keep where words meet their edges (``TextMarkRoom``), as ``TextScripts`` draws the text atoms.
/// A ring's value sits inside the ring, with room all round, so a ring is held to its own frame.
extension ScriptRenderingMoleculeTests {
    /// The word for a kilogram in each language, a unit a price is given per, with no digits of its own.
    static let kilogram = ["hi": "किलो", "ta": "கிலோ", "te": "కిలో"]

    /// How far apart, in pixels, two parts' words in these scripts may start or end and still line up: as far as a
    /// bare text's ink reaches past its frame (``ScriptDrawing/textOverhang``), as their glyphs start and end their ink
    /// at differing distances from it. Stacked right to left, a unit price's ink ends 4 pixels past its price's in
    /// Hindi, 1 in Telugu and none in Tamil, where a toast's probes end 1 or 2 apart (``PartPlacement/textTolerance``).
    static let scriptTextTolerance = ScriptDrawing.textOverhang * ScriptDrawing.scale

    /// ₹99 a kilogram, in `sample`'s language.
    static func unitPrice(in sample: ScriptSample) throws -> PriceText.UnitPrice {
        let unit = try #require(kilogram[sample.language])
        return PriceText.UnitPrice(Price(amount: 99, currencyCode: "INR"), per: Text(verbatim: unit))
    }

    @Test(
        "A price and its unit price are drawn in the script's own digits, inside the frame",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func priceText(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let lakh = Price(amount: 100_000, currencyCode: "INR")
        for emphasis in PriceText.Emphasis.allCases {
            let price = PriceText(lakh, emphasis: emphasis)
            try TextScripts.expectNativeDigits(price, sample: sample, textSize: textSize, "\(emphasis)")
        }
        let unitPrice = try Self.unitPrice(in: sample)
        // "Free" has no digits, so beside it the two drawings can differ only by the unit price's.
        let free = PriceText(Price(amount: 0, currencyCode: "INR"), unitPrice: unitPrice)
        try TextScripts.expectNativeDigits(free, sample: sample, textSize: textSize, "the unit price")
        let both = PriceText(Price(amount: 249, currencyCode: "INR"), unitPrice: unitPrice)
        try TextScripts.expectInside(both, textSize: textSize, locale: sample.nativeDigits, "with its unit price")
    }

    @Test(
        "A unit price sits after its price on the line, and under it at the leading edge at accessibility sizes",
        arguments: ScriptRenderingTests.textSizes, ComponentDirection.directions
    )
    func priceTextStacks(textSize: DynamicTypeSize, direction: LayoutDirection) throws {
        let palette = Theme.solid.palette(for: .light)
        for sample in ScriptSample.all {
            let price = PriceText(Price(amount: 249, currencyCode: "INR"), unitPrice: try Self.unitPrice(in: sample))
                .environment(\.dynamicTypeSize, textSize)
                .environment(\.locale, sample.nativeDigits)
            // The amount is drawn in the primary text colour, the unit price in the secondary.
            let placement = try PartPlacement.of(
                palette.secondaryText,
                against: palette.primaryText,
                in: try ComponentDirection.draw(price, in: .solid, direction: direction),
                direction: direction,
                tolerance: Self.scriptTextTolerance
            )
            let expected = textSize.isAccessibilitySize ? PartPlacement.below(.leading) : .after
            #expect(placement == expected, "\(sample.language), \(direction): \(placement)")
        }
    }

    @Test(
        "A struck price, alone and beside the price to pay, is drawn in the script's own digits, inside the frame",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func originalPriceText(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let mrp = Price(amount: 1_999, currencyCode: "INR")
        let original = OriginalPriceText(mrp, caption: Text(verbatim: sample.label))
        try TextScripts.expectNativeDigits(original, sample: sample, textSize: textSize, "struck through")
        // As an app shows it, after the price people pay.
        let beside = HStack(alignment: .firstTextBaseline) {
            PriceText(Price(amount: 1_499, currencyCode: "INR"))
            original
        }
        try TextScripts.expectInside(beside, textSize: textSize, locale: sample.nativeDigits, "beside the price")
    }

    @Test(
        "A struck price sits after its caption on the line, and under it at the leading edge at accessibility sizes",
        arguments: ScriptRenderingTests.textSizes, ComponentDirection.directions
    )
    func originalPriceTextStacks(textSize: DynamicTypeSize, direction: LayoutDirection) throws {
        let palette = Theme.solid.palette(for: .light)
        for sample in ScriptSample.all {
            let caption = ComponentDirection.probe(ComponentDirection.red)
            let original = OriginalPriceText(Price(amount: 1_999, currencyCode: "INR"), caption: caption)
                .environment(\.dynamicTypeSize, textSize)
                .environment(\.locale, sample.nativeDigits)
            // The struck amount is drawn in the secondary text colour, the caption here in a probe's.
            let placement = try PartPlacement.of(
                palette.secondaryText,
                against: ComponentDirection.red,
                in: try ComponentDirection.draw(original, in: .solid, direction: direction),
                direction: direction,
                tolerance: Self.scriptTextTolerance
            )
            let expected = textSize.isAccessibilitySize ? PartPlacement.below(.leading) : .after
            #expect(placement == expected, "\(sample.language), \(direction): \(placement)")
        }
    }
}
