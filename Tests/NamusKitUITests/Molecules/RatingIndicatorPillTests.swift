import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A rating drawn as a filled pill in the tone of its band, which the app gives: "4.3 ★".
@MainActor
struct RatingIndicatorPillTests {
    static let rating = RatingSummary(average: 4.3, count: 1_204)

    static func pill(_ summary: RatingSummary = rating, tone: Tone = .success) -> some View {
        RatingIndicator(summary).ratingIndicatorStyle(.pill(tone: tone))
    }

    @Test("VoiceOver reads a pill as it reads the rating, as one element, with no count it doesn't show")
    func words() {
        let words = AppliedAccessibilityReading.values(in: Self.pill()).map(AccessibilityWords.init)
        #expect(words.contains { $0.label == "Rated 4.3 out of 5" && $0.value == nil })
        #expect(!words.contains { $0.value == "1,204 ratings" })
        let whole = AppliedAccessibilityReading.values(in: Self.pill(RatingSummary(average: 4, count: 3)))
        let wholeWords = whole.map(AccessibilityWords.init)
        #expect(wholeWords.contains { $0.label == "Rated 4.0 out of 5" }, "as the pill shows it")
    }

    @Test("It's filled in the band's tone the app gives, with the number and star in the colour that reads on it",
          arguments: Tone.allCases)
    func toneFill(tone: Tone) throws {
        let palette = Theme.solid.palette(for: .light)
        let pixels = try ComponentDirection.draw(Self.pill(tone: tone), in: .solid, direction: .leftToRight)
        #expect(!pixels.rows(showing: palette[tone].fill).isEmpty, "filled in the tone")
        #expect(!pixels.rows(showing: palette[tone].onFill).isEmpty, "the number and star on it")
    }

    @Test("Without the pill style it draws as it always has: no fill behind it")
    func automaticUnchanged() throws {
        let palette = Theme.solid.palette(for: .light)
        let plain = try ComponentDirection.draw(
            RatingIndicator(Self.rating, style: .compact).ratingIndicatorStyle(.automatic),
            in: .solid,
            direction: .leftToRight
        )
        #expect(plain.rows(showing: palette.success.fill).isEmpty)
        let words = AppliedAccessibilityReading.values(in: RatingIndicator(Self.rating)).map(AccessibilityWords.init)
        #expect(words.contains { $0.label == "Rated 4.3 out of 5" && $0.value == "1,204 ratings" })
    }

    @Test("Before anyone has rated it, a pill shows nothing and VoiceOver hears nothing of it")
    func hiddenWithoutRatings() {
        let empty = RatingSummary(average: 0, count: 0)
        #expect(OffscreenDrawing.image(of: Self.pill(empty)) == nil, "nothing drawn")
        let words = AppliedAccessibilityReading.values(in: Self.pill(empty)).map(AccessibilityWords.init)
        #expect(!words.contains { $0.label == "No ratings yet" })
    }

    @Test(
        "The number draws in each script's digits, at the default size and the largest, inside the pill",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectNativeDigits(Self.pill(), sample: sample, textSize: textSize)
    }
}
