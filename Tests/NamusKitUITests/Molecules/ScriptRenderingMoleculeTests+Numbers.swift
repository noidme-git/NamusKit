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
/// room the kit's views keep where words meet their edges (``TextMarkRoom``), as the text atoms are, and checked by
/// ``ComponentScripts``. A ring's value sits inside the ring, with room all round, so a ring is held to its own frame.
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
            let price = PriceText(lakh, emphasis: emphasis).textMarkRoom()
            try ComponentScripts.expectNativeDigits(price, sample: sample, textSize: textSize, "\(emphasis)")
        }
        let unitPrice = try Self.unitPrice(in: sample)
        // "Free" has no digits, so beside it the two drawings can differ only by the unit price's.
        let free = PriceText(Price(amount: 0, currencyCode: "INR"), unitPrice: unitPrice).textMarkRoom()
        try ComponentScripts.expectNativeDigits(free, sample: sample, textSize: textSize, "the unit price")
        let both = PriceText(Price(amount: 249, currencyCode: "INR"), unitPrice: unitPrice).textMarkRoom()
        try ComponentScripts.expectInside(both, textSize: textSize, locale: sample.nativeDigits, "with its unit price")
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
        let struck = original.textMarkRoom()
        try ComponentScripts.expectNativeDigits(struck, sample: sample, textSize: textSize, "struck through")
        // As an app shows it, after the price people pay.
        let beside = HStack(alignment: .firstTextBaseline) {
            PriceText(Price(amount: 1_499, currencyCode: "INR"))
            original
        }
        .textMarkRoom()
        try ComponentScripts.expectInside(beside, textSize: textSize, locale: sample.nativeDigits, "beside the price")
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

    /// A countdown's digits are the system's timer, counted as it's drawn, so its check compares the native drawing
    /// with drawings in Latin digits made just before and just after it, which must match
    /// (``ComponentScripts/drawsNativeDigitsWhileCounting(_:sample:textSize:)``).
    @Test(
        "A countdown's time left is drawn in the script's own digits, running and ending soon, inside its frame",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func countdownText(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let endedText = Text(verbatim: sample.label)
        // Two hours, fourteen minutes and nine seconds left; then half an hour, inside the last hour it warns in.
        let left: [(String, TimeInterval)] = [("running", 8_049), ("ending soon", 1_800)]
        for (name, seconds) in left {
            let countdown = CountdownText(until: .now.addingTimeInterval(seconds), endedText: endedText).textMarkRoom()
            try ComponentScripts.expectNativeDigitsWhileCounting(countdown, sample: sample, textSize: textSize, name)
        }
        // With Differentiate Without Color, an hourglass about a line wide leads the time once it's ending soon, so the
        // countdown is wider than without the setting by at least half its height (on the Mac, 28 pixels against 20).
        // A second that turns between the two drawings narrows the time by 6 pixels at most, since only Tamil's digits
        // here differ in width.
        let soon = CountdownText(until: .now.addingTimeInterval(1_800), endedText: endedText).textMarkRoom()
        let plain = try ScriptDrawing.draw(soon, textSize: textSize, locale: sample.nativeDigits)
        let marked = try ScriptDrawing.draw(
            soon,
            textSize: textSize,
            locale: sample.nativeDigits,
            differentiatesWithoutColor: true
        )
        #expect(
            marked.frame.width - plain.frame.width >= plain.frame.height / 2,
            "ending soon: an hourglass leads the time (\(plain.frame.width) to \(marked.frame.width) pixels wide)"
        )
        #expect(marked.pixels.isVisible(inside: marked.frame), "ending soon, with its hourglass: draws")
        #expect(!marked.overflows, "ending soon, with its hourglass: drawn outside its frame")
    }

    /// Two people compare a code on phones set to different languages, so its digits are drawn as they're given.
    @Test(
        "A code's digits stay as given where the locale writes its own, and its groups go fewer to a row when narrow",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func codeGroupsText(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let digits = "052171390645231098765432109876543210987654321098765432101234"
        let code = CodeGroupsText(digits, groupLength: 5).textMarkRoom()
        let native = try ComponentScripts.expectInside(
            code,
            textSize: textSize,
            locale: sample.nativeDigits,
            "as given"
        )
        let latin = try ScriptDrawing.draw(code, textSize: textSize, locale: sample.latinDigits)
        #expect(!ScriptDrawing.differ(native, latin), "the code's digits are drawn as given, never in the script's")
        // Four groups to a row take its whole width, so in half of it no more than two fit. Drawn just as the same code
        // with at most two to a row, its groups are whole, as many to a row as fit, and none is broken over two lines.
        let wrapped = try ComponentScripts.expectWhole(
            code,
            textSize: textSize,
            locale: sample.nativeDigits,
            "in a narrow space"
        )
        let twoToARow = try ScriptDrawing.draw(
            CodeGroupsText(digits, groupLength: 5, maximumGroupsPerRow: 2).textMarkRoom(),
            textSize: textSize,
            locale: sample.nativeDigits,
            width: wrapped.width
        )
        #expect(
            !ScriptDrawing.differ(wrapped.narrow, twoToARow),
            "in \(wrapped.width) points: drawn as the code with at most two whole groups to a row"
        )
    }

    @Test(
        "A ring's value is drawn in the script's own digits, and inside the ring or not at all at every control size",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func ringValue(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try Self.checkRingValue("gauge", sample: sample, textSize: textSize) { value in
            Gauge(value: 0.6) {
                EmptyView()
            } currentValueLabel: {
                value
            }
            .gaugeStyle(.ring)
        }
        try Self.checkRingValue("progress", sample: sample, textSize: textSize) { value in
            ProgressView(value: 0.6) {
                EmptyView()
            } currentValueLabel: {
                value
            }
            .progressViewStyle(.ring)
        }
    }

    @Test(
        "The words under a ring show whole, wrapped in a narrow space, inside its frame, over neither ring nor value",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func ringLabels(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try Self.checkRingWords("gauge", sample: sample, textSize: textSize) { title in
            Gauge(value: 0.6) {
                title
            } currentValueLabel: {
                Text(0.6, format: .percent)
            }
            .gaugeStyle(.ring)
        }
        try Self.checkRingWords("progress", sample: sample, textSize: textSize) { title in
            ProgressView(value: 0.4) {
                title
            } currentValueLabel: {
                Text(0.4, format: .percent)
            }
            .progressViewStyle(.ring)
        }
    }

    /// The rings whose words wait for the room ``TextMarkRoom`` keeps below them: RingProgressViewStyle changes on
    /// the organisms branches too, so it takes the room after that merge. Until then, where the words' own marks
    /// reach past a frame, as Tamil's and Telugu's below the line do, they're drawn past its bottom edge. Once it has
    /// the room, empty this: the known issue fails until it's gone.
    static let ringWordsAwaitingMerge: Set<String> = ["progress"]

    /// Checks, as ``ScriptRenderingTests/checkTitle(_:textSize:width:make:)`` does, that `sample`'s title shows whole
    /// under the ring `make` builds around it, wrapped in a label's narrow space; a ring in
    /// ``ringWordsAwaitingMerge`` may draw words whose marks reach past a frame past its own.
    private static func checkRingWords(
        _ name: String,
        sample: ScriptSample,
        textSize: DynamicTypeSize,
        make: (Text) -> some View
    ) throws {
        let width = ScriptRenderingTests.labelWidth
        guard ringWordsAwaitingMerge.contains(name) else {
            try ScriptRenderingTests.checkTitle(sample.title, textSize: textSize, width: width, make: make)
            return
        }
        let bare = try ScriptDrawing.draw(Text(verbatim: sample.title).textRole(.footnote), textSize: textSize)
        let marksPassAFrame = bare.overflows
        try withKnownIssue("\(name): its words take their room after the organisms merge") {
            try ScriptRenderingTests.checkTitle(sample.title, textSize: textSize, width: width, make: make)
        } when: {
            marksPassAFrame
        } matching: { issue in
            issue.comments.contains { $0.rawValue.hasPrefix("drawn outside the view") }
        }
    }

    /// The ring with room in its hole for 60%, shrunk as far as a ring's value may be, at `textSize` on every platform:
    /// the regular one at the default text size, the extra large one at accessibility sizes. Where text grows, as on
    /// iOS, a ring grows only half as large again while its value's caption type grows over three times by the
    /// largest size, so there a regular ring's hole, about 44 points square, can't hold 60% even shrunk, and the ring
    /// leaves it out, as it's built to; the extra large ring's hole, about 68 points, holds it.
    static func ringWithValueRoom(at textSize: DynamicTypeSize) -> ControlSize {
        textSize.isAccessibilitySize ? .extraLarge : .regular
    }

    /// Checks the value 60% inside the ring `make` builds around it: at every control size it's inside the ring's
    /// hole, over none of the ring, or not drawn at all where it can't fit even shrunk; in the ring with room for it at
    /// `textSize` (``ringWithValueRoom(at:)``) it shows, in the script's own digits.
    private static func checkRingValue(
        _ name: String,
        sample: ScriptSample,
        textSize: DynamicTypeSize,
        make: (Text) -> some View
    ) throws {
        let value = Text(0.6, format: .percent)
        func drawn(_ text: Text, _ controlSize: ControlSize, in locale: Locale) throws -> ScriptDrawing.Drawn {
            try ScriptDrawing.draw(make(text).controlSize(controlSize), textSize: textSize, locale: locale)
        }
        for controlSize in ControlSize.allCases {
            let shown = try drawn(value, controlSize, in: sample.nativeDigits)
            #expect(!shown.overflows, "\(name), \(controlSize): drawn outside the ring")
            let hidden = try drawn(value.foregroundStyle(Color.clear), controlSize, in: sample.nativeDigits)
            let ink = ScriptDrawing.titlePixels(shown: shown, hidden: hidden)
            #expect(
                ink.overlapping <= ScriptDrawing.noticeableDifference,
                "\(name), \(controlSize): the value draws over the ring"
            )
            guard controlSize == ringWithValueRoom(at: textSize) else { continue }
            #expect(ink.count > 0, "\(name), \(controlSize): the value shows in a ring with room for it")
            let latin = try drawn(value, controlSize, in: sample.latinDigits)
            #expect(ScriptDrawing.differ(shown, latin), "\(name), \(controlSize): drawn in the script's digits")
        }
    }
}
