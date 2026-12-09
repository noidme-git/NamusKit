import Foundation
import Testing
@testable import NamusKitUI

struct PercentReadingTests {
    /// A deal 99.6% claimed rounded to "100 percent" told a listener it was gone.
    @Test("VoiceOver hears a whole percentage, rounded down: 100 percent only when whole", arguments: [
        (0.996, "99%"), (1.0, "100%"), (0.674, "67%"), (0.004, "0%"), (1.4, "100%"), (-1.0, "0%"), (0.29, "29%"),
        (0.57, "57%"), (.nan, "0%")
    ])
    func spokenPercentage(value: Double, spoken: String) {
        let format = FloatingPointFormatStyle<Double>.Percent.percent
            .precision(.fractionLength(0))
            .locale(Locale(identifier: "en_US"))
        #expect(PercentReading.spokenFraction(value).formatted(format) == spoken)
    }
}
