import CoreGraphics
import Testing
@testable import NamusKitUI

/// The one rule the kit's controls and marks grow by with Dynamic Type.
struct DynamicTypeGrowthTests {
    @Test("Half again: grows with larger text up to 1.5 times, keeps its size for smaller text", arguments: [
        (0.8, 28), (1, 28), (1.25, 35), (1.5, 42), (3, 42), (.nan, 28), (.infinity, 28)
    ] as [(CGFloat, CGFloat)])
    func halfAgain(textScale: CGFloat, side: CGFloat) {
        #expect(DynamicTypeGrowth.halfAgain.scaled(28, textScale: textScale) == side)
    }

    @Test("Twice: grows with larger text up to twice the size, keeps its size for smaller text", arguments: [
        (0.8, 36), (1, 36), (1.25, 45), (2, 72), (3.5, 72), (.nan, 36)
    ] as [(CGFloat, CGFloat)])
    func twice(textScale: CGFloat, side: CGFloat) {
        #expect(DynamicTypeGrowth.twice.scaled(36, textScale: textScale) == side)
    }

    @Test("With the text: grows as far as larger text does, keeps its size for smaller text", arguments: [
        (0.8, 2), (1, 2), (2, 4), (3.1, 6), (.nan, 2), (.infinity, 2)
    ] as [(CGFloat, CGFloat)])
    func withText(textScale: CGFloat, length: CGFloat) {
        #expect(DynamicTypeGrowth.withText.scaled(2, textScale: textScale) == length)
    }

    @Test("Each control grows by the kit's rule for it")
    func controls() {
        #expect(SliderMetrics.growth == .halfAgain)
        #expect(TrackLook.growth == .halfAgain)
        #expect(SwatchMetrics.growth == .halfAgain)
        #expect(RingMetrics.growth == .halfAgain)
        #expect(IconButtonMetrics.growth == .twice)
        #expect(IndicatorDotMetrics.growth == .twice)
        #expect(StepMarkerMetrics.growth == .twice)
        #expect(TextMarkRoom.growth == .withText)
    }
}
