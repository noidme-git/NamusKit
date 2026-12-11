import Foundation
import SwiftUI
import Testing
@testable import NamusKitUI

struct GaugeTests {
    @Test("A gauge's value is kept between 0 and 1, and one that isn't a number counts as 0", arguments: [
        (-0.2, 0.0), (0.0, 0.0), (0.42, 0.42), (1.0, 1.0), (1.7, 1.0), (.nan, 0.0)
    ])
    func fraction(value: Double, expected: Double) {
        #expect(GaugeLook.fraction(value) == expected)
    }
}

@MainActor
struct GaugeAccessibilityTests {
    @Test("VoiceOver reads a gauge as one element: its label, then its value as a whole percentage")
    func reading() {
        let accessibility = GaugeLook.accessibility(value: 0.674)
        #expect(accessibility.element == .ignoringParts)
        #expect(accessibility.label == .configuration)
        #expect(accessibility.englishValue == "67%")
        #expect(GaugeLook.accessibility(value: 0.996).englishValue == "99%")
        #expect(!accessibility.isControl)
    }
}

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
                width: ScriptRenderingMoleculeTests.narrowWidth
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
