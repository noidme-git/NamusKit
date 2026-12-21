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

    @Test("A score is read to one decimal, rounded down so it reads the most only when it's full", arguments: [
        (4.96, "4.9 out of 5"),
        (5.0, "5 out of 5"),
        (4.0, "4 out of 5"),
        (0.0, "0 out of 5"),
        (4.3, "4.3 out of 5"),
        (2.9, "2.9 out of 5"),
        (7.0, "5 out of 5"),
        (-1.0, "0 out of 5")
    ])
    func roundedDown(value: Double, reading: String) {
        #expect(Self.spokenValue(Self.gauge(value, of: 5, style: RingGaugeStyle(reading: .outOf(5)))) == reading)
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
