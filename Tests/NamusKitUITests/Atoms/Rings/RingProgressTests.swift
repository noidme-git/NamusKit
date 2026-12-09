import Foundation
import SwiftUI
import Testing
@testable import NamusKitUI

struct RingProgressTests {
    private static let date = Date(timeIntervalSinceReferenceDate: 1_000.25)

    @Test("A determinate ring fills to its value, kept within 0 and 1, and always shows a short arc", arguments: [
        (0.0, RingProgressLook.minimumVisibleShare), (0.4, 0.4), (1.0, 1.0), (1.7, 1.0), (-0.5, 0.02), (.nan, 0.02)
    ])
    func determinate(fraction: Double, end: Double) {
        for motion in Theme.MotionStyle.allCases {
            let span = RingProgressLook.span(fraction: fraction, at: Self.date, motion: motion)
            #expect(span.lowerBound == 0)
            #expect(abs(span.upperBound - end) < 1e-12)
            #expect(!RingProgressLook.isTurning(fraction: fraction, motion: motion))
        }
    }

    @Test("An indeterminate ring is a quarter arc that turns once a second")
    func indeterminate() {
        let span = RingProgressLook.span(fraction: nil, at: Self.date, motion: .standard)
        #expect(abs(span.lowerBound - 0.25) < 1e-9)
        #expect(abs(span.upperBound - span.lowerBound - RingProgressLook.indeterminateShare) < 1e-12)
        let later = Self.date.addingTimeInterval(RingProgressLook.turnDuration / 2)
        #expect(abs(RingProgressLook.turn(at: later) - 0.75) < 1e-9)
        let aTurnLater = Self.date.addingTimeInterval(RingProgressLook.turnDuration)
        #expect(abs(RingProgressLook.turn(at: aTurnLater) - RingProgressLook.turn(at: Self.date)) < 1e-9)
        #expect(RingProgressLook.turn(at: Date(timeIntervalSinceReferenceDate: -0.25)) >= 0)
    }

    @Test("Where motion is reduced, an indeterminate arc stays still at the top", arguments: [
        Theme.MotionStyle.calm, .standard, .expressive
    ])
    func reducedMotion(motion: Theme.MotionStyle) {
        #expect(RingProgressLook.isTurning(fraction: nil, motion: motion))
        #expect(!RingProgressLook.isTurning(fraction: nil, motion: .reduced))
        #expect(RingProgressLook.span(fraction: nil, at: Self.date, motion: .reduced) == 0...0.25)
        // Reduce Motion reaches the ring through the resolved theme.
        var theme = Theme.glass
        theme.motion = motion
        let resolved = ResolvedTheme(theme: theme, settings: AccessibilityPreferences(reducesMotion: true))
        #expect(!RingProgressLook.isTurning(fraction: nil, motion: resolved.motion))
    }

    /// The percentage itself is a ``PercentReading``, a whole percentage rounded down, which `PercentReadingTests`
    /// checks; a formatted `Text` can't be compared with another, so this checks that it's that reading and not the
    /// other.
    @Test("VoiceOver reads the label, then a percentage, and hears that it changes often")
    func determinateReading() {
        for fraction in [0.0, 0.4, 0.996, 1.0] {
            let element = RingProgressLook.element(fraction: fraction)
            #expect(element.label == nil, "the progress view's own label")
            #expect(element.value != nil)
            #expect(element.value != RingProgressLook.inProgress)
            #expect(element.traits == .updatesFrequently)
            #expect(!element.isHidden)
            #expect(element.actions.isEmpty)
            #expect(element.hitSide == 0)
        }
    }

    @Test("Without a fraction, VoiceOver reads \"In progress\", from the kit's own words")
    func indeterminateReading() {
        let element = RingProgressLook.element(fraction: nil)
        #expect(element.value == RingProgressLook.inProgress)
        #expect(element.traits == .updatesFrequently)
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
                    let colour = SliderTrackLook.fill(tone: tone, isEnabled: isEnabled, in: testCase.palette)
                    for surface in testCase.surfaces {
                        let ratio = colour.contrastRatio(with: surface)
                        #expect(testCase.nonText.isMet(by: ratio), "\(testCase.name), \(tone), \(isEnabled): \(ratio)")
                    }
                }
            }
        }
    }
}
