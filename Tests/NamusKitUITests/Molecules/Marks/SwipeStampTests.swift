import SwiftUI
import Testing
@testable import NamusKitUI

struct SwipeStampTests {
    /// A drag's progress and the stamp's opacity at it.
    struct OpacityCase: Sendable, CustomTestStringConvertible {
        let progress: Double
        let opacity: Double

        var testDescription: String {
            "\(progress)"
        }
    }

    @Test("A stamp's opacity follows the drag's progress, from hidden at 0 to shown at 1", arguments: [
        OpacityCase(progress: 0, opacity: 0),
        OpacityCase(progress: 0.25, opacity: 0.25),
        OpacityCase(progress: 0.5, opacity: 0.5),
        OpacityCase(progress: 1, opacity: 1),
        OpacityCase(progress: -0.4, opacity: 0),
        OpacityCase(progress: 2.5, opacity: 1),
        OpacityCase(progress: .nan, opacity: 0),
        OpacityCase(progress: .infinity, opacity: 1),
        OpacityCase(progress: -.infinity, opacity: 0)
    ])
    func opacity(of testCase: OpacityCase) {
        #expect(SwipeStamp.opacity(for: testCase.progress) == testCase.opacity)
    }

    @Test("A stamp tinted in each tone reads over media: its surface takes the tone, its words the colour on it",
          arguments: Theme.Family.allCases)
    func surface(family: Theme.Family) {
        for tone in Tone.allCases {
            let request = SurfaceRequest(role: .overlayOnMedia, tint: tone)
            for appearance in Appearance.allCases {
                let look = SurfaceLook(request, in: family.theme, appearance: appearance)
                guard case .color(let fill)? = look.fill, case .palette(let words) = look.foreground else {
                    // Liquid Glass: tinted, with white words over the dimming for them.
                    #expect(look.liquidGlass?.tint != nil, "\(family), \(tone), \(appearance)")
                    continue
                }
                let requirement: ContrastRequirement = appearance.isIncreasedContrast ? .enhancedText : .text
                let ratio = words.contrastRatio(with: fill)
                #expect(requirement.isMet(by: ratio), "\(family), \(tone), \(appearance): \(ratio)")
            }
        }
    }
}

struct SwipeStampAccessibilityTests {
    @Test("VoiceOver skips it, since the card names its actions in place of the gesture")
    func hidden() {
        #expect(SwipeStamp.accessibility.isHidden)
        #expect(!SwipeStamp.accessibility.isControl)
    }
}
