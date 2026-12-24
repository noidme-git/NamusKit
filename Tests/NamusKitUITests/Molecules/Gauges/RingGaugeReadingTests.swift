import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A ring gauge that reads its value out of a number, such as a score out of 5, rather than as a percentage.
@MainActor
struct RingGaugeReadingTests {
    /// A gauge at `value` of 0 to `maximum`, labelled "Score", in `style`, with no value label of the app's.
    static func gauge(_ value: Double, of maximum: Double, style: RingGaugeStyle) -> some View {
        Gauge(value: value, in: 0...maximum) {
            Text(verbatim: "Score")
        }
        .gaugeStyle(style)
    }

    /// The value VoiceOver hears of `gauge`, in English.
    static func spokenValue(_ gauge: some View) -> String? {
        AppliedAccessibilityReading.values(in: gauge).compactMap { AccessibilityWords($0).value }.first
    }

    @Test("Read out of 5, VoiceOver hears the score and the most it can be, not a percentage")
    func outOf() {
        #expect(Self.spokenValue(Self.gauge(4.3, of: 5, style: RingGaugeStyle(reading: .outOf(5)))) == "4.3 out of 5")
        #expect(Self.spokenValue(Self.gauge(8.5, of: 10, style: .ring(tone: .success, reading: .outOf(10))))
            == "8.5 out of 10")
    }

    @Test("A percentage stays the default: a gauge's reading is unchanged unless the app asks for another")
    func percentStaysTheDefault() {
        #expect(Self.spokenValue(Self.gauge(4.3, of: 5, style: RingGaugeStyle())) == "86%")
        #expect(Self.spokenValue(Self.gauge(4.3, of: 5, style: .ring)) == "86%")
    }

    @Test("A score is read to the nearest tenth, with one decimal, and never past the gauge's ends", arguments: [
        (5.0, "5.0 out of 5"),
        (0.0, "0.0 out of 5"),
        (7.0, "5.0 out of 5"),
        (-1.0, "0.0 out of 5")
    ])
    func keptWithinItsEnds(value: Double, reading: String) {
        #expect(Self.spokenValue(Self.gauge(value, of: 5, style: RingGaugeStyle(reading: .outOf(5)))) == reading)
    }

    /// The ring rounded its score down, with no decimal where it was whole, while a rating indicator writes the nearest
    /// with one decimal: one average of 4.26 on one page showed and read 4.2 in a ring and 4.3 in a pill.
    @Test("A score out of 5 is written as a rating indicator writes the same average, shown and read", arguments: [
        (4.26, "4.3"),
        (4.96, "5.0"),
        (4.0, "4.0"),
        (4.3, "4.3"),
        (2.9, "2.9")
    ])
    func writtenAsARating(average: Double, written: String) {
        let ring = Self.gauge(average, of: 5, style: RingGaugeStyle(reading: .outOf(5)))
        #expect(Self.spokenValue(ring) == "\(written) out of 5")
        #expect(RingGaugeStyle.Reading.outOf(5).shownText(fraction: average / 5)?.spokenWords == written)
        let pill = RatingIndicator(RatingSummary(average: average, count: 12))
            .ratingIndicatorStyle(.pill(tone: .success))
        let pillWords = AppliedAccessibilityReading.values(in: pill).map(AccessibilityWords.init)
        #expect(pillWords.contains { $0.label == "Rated \(written) out of 5" })
    }

    @Test("The score is the gauge's share of the number, so the gauge's range runs from 0 to it")
    func shareOfTheNumber() {
        func gauge(_ value: Double, in range: ClosedRange<Double>) -> some View {
            Gauge(value: value, in: range) {
                Text(verbatim: "Score")
            }
            .gaugeStyle(.ring(reading: .outOf(5)))
        }
        #expect(Self.spokenValue(gauge(4.3, in: 0...5)) == "4.3 out of 5")
        #expect(Self.spokenValue(gauge(0.86, in: 0...1)) == "4.3 out of 5", "a share of 1, the gauge's default range")
        #expect(Self.spokenValue(gauge(4.3, in: 1...5)) == "4.1 out of 5", "a scale from 1 reads its share, short")
    }

    @Test("Inside the ring it shows the score where the app gives no value label, as it reads")
    func showsTheScore() throws {
        #expect(RingGaugeStyle.Reading.outOf(5).shownText(fraction: 0.86)?.spokenWords == "4.3")
        #expect(RingGaugeStyle.Reading.percent.shownText(fraction: 0.86) == nil, "a percentage shows the app's label")
        let percent = try #require(OffscreenDrawing.image(of: Self.gauge(4.3, of: 5, style: .ring).theme(.solid)))
        let score = try #require(
            OffscreenDrawing.image(of: Self.gauge(4.3, of: 5, style: RingGaugeStyle(reading: .outOf(5))).theme(.solid))
        )
        let percentInk = try #require(Pixels(percent)).ink
        let scoreInk = try #require(Pixels(score)).ink
        #expect(scoreInk > percentInk, "the score's digits inside the ring")
    }

    @Test(
        "The score inside the ring draws in each script's digits, at the default size and the largest",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectNativeDigits(
            Self.gauge(3.7, of: 5, style: RingGaugeStyle(reading: .outOf(5))).controlSize(.large),
            sample: sample,
            textSize: textSize
        )
    }
}
