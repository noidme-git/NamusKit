import CoreGraphics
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

    /// A deal 99.6% claimed rounded to "100 percent" told a listener it was gone.
    @Test("VoiceOver hears a whole percentage, rounded down: 100 percent only when full", arguments: [
        (0.996, "99%"), (1.0, "100%"), (0.674, "67%"), (0.004, "0%"), (1.4, "100%"), (-1.0, "0%"), (0.29, "29%"),
        (0.57, "57%")
    ])
    func spokenPercentage(value: Double, spoken: String) {
        let format = FloatingPointFormatStyle<Double>.Percent.percent
            .precision(.fractionLength(0))
            .locale(Locale(identifier: "en_US"))
        #expect(GaugeLook.spokenFraction(value).formatted(format) == spoken)
    }

    @Test(
        "The value's label fits the largest square inside the ring's inner circle",
        arguments: [32, 52, 80] as [CGFloat]
    )
    func labelSide(side: CGFloat) {
        let inner = side * (1 - 2 * RingGaugeMetrics.thicknessShare)
        let labelSide = RingGaugeMetrics.labelSide(side)
        #expect(abs(labelSide * labelSide * 2 - inner * inner) < 0.001)
        #expect(RingGaugeMetrics.labelSide(0) == 0)
    }

    @Test("An empty ring draws nothing, and a full one a closed band a tenth as thick as it's wide")
    func ringArc() {
        let rect = CGRect(x: 0, y: 0, width: 100, height: 100)
        #expect(RingArc(fraction: 0).path(in: rect).isEmpty)
        let full = RingArc(fraction: 1).path(in: rect)
        #expect(full.contains(CGPoint(x: 50, y: 5)))
        #expect(full.contains(CGPoint(x: 95, y: 50)))
        #expect(!full.contains(CGPoint(x: 50, y: 50)))
        #expect(!full.contains(CGPoint(x: 50, y: 12)))
    }

    @Test("A quarter ring runs clockwise from the top: through the trailing side, not the leading one")
    func ringDirection() {
        let rect = CGRect(x: 0, y: 0, width: 100, height: 100)
        let quarter = RingArc(fraction: 0.25).path(in: rect)
        let diagonal = 45 * cos(CGFloat.pi / 4)
        #expect(quarter.contains(CGPoint(x: 50 + diagonal, y: 50 - diagonal)))
        #expect(!quarter.contains(CGPoint(x: 50 - diagonal, y: 50 - diagonal)))
        #expect(!quarter.contains(CGPoint(x: 50, y: 95)))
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
