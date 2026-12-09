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
}
