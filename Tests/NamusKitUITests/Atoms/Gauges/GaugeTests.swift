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
