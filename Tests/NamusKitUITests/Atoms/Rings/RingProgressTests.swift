import Foundation
import SwiftUI
import Testing
@testable import NamusKitUI

struct RingProgressTests {
    private static let date = Date(timeIntervalSinceReferenceDate: 1_000.25)

    @Test("A determinate ring fills to its value, kept within 0 and 1, and always shows a short arc", arguments: [
        (0.0, RingProgressLook.minimumVisibleShare), (0.4, 0.4), (1.0, 1.0), (1.7, 1.0), (-0.5, 0.02), (.nan, 0.02)
    ])
    func determinate(fraction: Double, end: Double) throws {
        for motion in Theme.MotionStyle.allCases {
            let spans = RingProgressLook.spans(fraction: fraction, at: Self.date, motion: motion)
            #expect(spans.count == 1)
            let span = try #require(spans.first)
            #expect(span.lowerBound == 0)
            #expect(abs(span.upperBound - end) < 1e-12)
            #expect(!RingProgressLook.isTurning(fraction: fraction, motion: motion))
        }
    }

    @Test("An indeterminate ring is a quarter arc that turns once a second")
    func indeterminate() throws {
        let spans = RingProgressLook.spans(fraction: nil, at: Self.date, motion: .standard)
        #expect(spans.count == 1)
        let span = try #require(spans.first)
        #expect(abs(span.lowerBound - 0.25) < 1e-9)
        #expect(abs(span.upperBound - span.lowerBound - RingProgressLook.indeterminateShare) < 1e-12)
        let later = Self.date.addingTimeInterval(RingProgressLook.turnDuration / 2)
        #expect(abs(RingProgressLook.turn(at: later) - 0.75) < 1e-9)
        let aTurnLater = Self.date.addingTimeInterval(RingProgressLook.turnDuration)
        #expect(abs(RingProgressLook.turn(at: aTurnLater) - RingProgressLook.turn(at: Self.date)) < 1e-9)
        #expect(RingProgressLook.turn(at: Date(timeIntervalSinceReferenceDate: -0.25)) >= 0)
    }

    @Test("Where motion is reduced, an indeterminate ring stands still", arguments: [
        Theme.MotionStyle.calm, .standard, .expressive
    ])
    func reducedMotion(motion: Theme.MotionStyle) {
        #expect(RingProgressLook.isTurning(fraction: nil, motion: motion))
        #expect(!RingProgressLook.isTurning(fraction: nil, motion: .reduced))
        let later = Self.date.addingTimeInterval(RingProgressLook.turnDuration / 3)
        #expect(
            RingProgressLook.spans(fraction: nil, at: Self.date, motion: .reduced)
                == RingProgressLook.spans(fraction: nil, at: later, motion: .reduced)
        )
        // Reduce Motion reaches the ring through the resolved theme.
        var theme = Theme.glass
        theme.motion = motion
        let resolved = ResolvedTheme(theme: theme, settings: AccessibilityPreferences(reducesMotion: true))
        #expect(!RingProgressLook.isTurning(fraction: nil, motion: resolved.motion))
    }

    /// The percentage itself is a ``PercentReading``, a whole percentage rounded down, which `PercentReadingTests`
    /// checks in full; this reads it in English.
    @Test("VoiceOver reads the ring as one element, by its label, then a whole percentage, and hears it changes often",
          arguments: [(0.0, "0%"), (0.4, "40%"), (0.996, "99%"), (1.0, "100%")])
    func determinateReading(fraction: Double, spoken: String) {
        let accessibility = RingProgressLook.accessibility(fraction: fraction)
        #expect(accessibility.element == .combined)
        #expect(accessibility.label == .own, "the progress view's own label")
        #expect(accessibility.value == PercentReading.spokenValue(fraction))
        #expect(accessibility.englishValue == spoken)
        #expect(accessibility.traits == .updatesFrequently)
        #expect(!accessibility.isHidden)
        #expect(accessibility.actions.isEmpty)
        #expect(!accessibility.isControl)
    }

    /// The current value's label was hidden by a modifier of its own, outside the seam, so a ring that read it into
    /// its element, and so said the percentage twice, failed nothing.
    @Test("Drawn, the ring applies its one element, and its current value's label is left out of it")
    @MainActor
    func drawnReading() {
        let ring = ProgressView(value: 0.4) {
            Text(verbatim: "Sending")
        } currentValueLabel: {
            Text(verbatim: "40%")
        }
        .progressViewStyle(.ring)
        let applied = AppliedAccessibilityReading.values(in: ring)
        #expect(applied.contains(RingProgressLook.accessibility(fraction: 0.4)))
        #expect(applied.contains(RingValueLabel<Text>.accessibility))
        #expect(RingValueLabel<Text>.accessibility.isHidden)
        let withoutValueLabel = AppliedAccessibilityReading.values(
            in: ProgressView(value: 0.4) { Text(verbatim: "Sending") }.progressViewStyle(.ring)
        )
        #expect(withoutValueLabel == [RingProgressLook.accessibility(fraction: 0.4)], "only the value's label hides")
    }

    @Test("Without a fraction, VoiceOver reads \"In progress\", from the kit's own words")
    func indeterminateReading() {
        let accessibility = RingProgressLook.accessibility(fraction: nil)
        #expect(accessibility.value == .kit(RingProgressLook.inProgress))
        #expect(accessibility.englishValue == "In progress")
        #expect(accessibility.traits == .updatesFrequently)
        #expect(StringCatalogTests.kitWords.contains("In progress"))
    }

    /// A hold set its progress to 1 in a two-second linear animation, and the ring's own spring replaced it: the ring
    /// showed full long before the hold acted.
    @Test("A value that moves in an animation of its own moves in it; others ease in the theme's motion")
    func followsTheCallersAnimation() {
        let hold = Animation.linear(duration: 2)
        for motion in Theme.MotionStyle.allCases {
            #expect(RingProgressLook.animation(for: Transaction(animation: hold), motion: motion) == hold)
            #expect(RingProgressLook.animation(for: Transaction(), motion: motion) == motion.animation(.standard))
            var still = Transaction()
            still.disablesAnimations = true
            #expect(RingProgressLook.animation(for: still, motion: motion) == nil)
        }
    }

    @Test("The arc stands out on every surface in every tone, and while disabled")
    func arcContrast() {
        for testCase in ContrastCases.cases {
            for tone in Tone.allCases {
                for isEnabled in [true, false] {
                    let colour = TrackLook.fill(tone: tone, isEnabled: isEnabled, in: testCase.palette)
                    for surface in testCase.surfaces {
                        let ratio = colour.contrastRatio(with: surface)
                        #expect(testCase.nonText.isMet(by: ratio), "\(testCase.name), \(tone), \(isEnabled): \(ratio)")
                    }
                }
            }
        }
    }

    /// A still quarter arc at the top was what a determinate 25% draws, so with Reduce Motion a task of unknown length
    /// read as a quarter done.
    @Test("A still indeterminate ring is evenly spaced dashes, a picture no value draws", arguments: [
        0.0, 0.02, 0.125, 0.25, 0.5, 0.0625, 1.0
    ])
    func stillRingIsNoValue(fraction: Double) {
        let still = RingProgressLook.spans(fraction: nil, at: Self.date, motion: .reduced)
        #expect(still != RingProgressLook.spans(fraction: fraction, at: Self.date, motion: .reduced))
        #expect(still.count == RingProgressLook.stillDashCount)
        #expect(still.count > 1, "a value is always one arc")
        let share = 1 / Double(RingProgressLook.stillDashCount)
        for (index, dash) in still.enumerated() {
            #expect(abs(dash.lowerBound - Double(index) * share) < 1e-12)
            #expect(abs(dash.upperBound - dash.lowerBound - share / 2) < 1e-12, "dashes and gaps are equal")
        }
    }
}
