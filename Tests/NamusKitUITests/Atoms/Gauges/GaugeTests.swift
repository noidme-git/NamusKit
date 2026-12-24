import Foundation
import NamusKitUITesting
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
