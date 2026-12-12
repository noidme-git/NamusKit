import SwiftUI
import Testing
@testable import NamusKitUI

/// A capacity gauge's words meet its top and its sides, where the marks Devanagari, Tamil and Telugu draw past a line's
/// box would pass its frame: a Devanagari word such as प्रतिक्रियाएँ draws its headline past the start of its line.
@MainActor
struct CapacityGaugeScriptTests {
    @Test(
        "A label in each script draws whole, and inside a capacity gauge on a narrow phone, at every text size",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        for words in [sample.label, sample.title] {
            try ScriptRenderingTests.checkTitle(
                words,
                textSize: textSize,
                width: ScriptRenderingTests.narrowWidth
            ) { label in
                Gauge(value: 0.4) {
                    label
                } currentValueLabel: {
                    Text(verbatim: "40%")
                }
                .gaugeStyle(.capacity)
            }
        }
    }
}
