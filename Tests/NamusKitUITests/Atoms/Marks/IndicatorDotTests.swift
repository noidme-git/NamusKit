import SwiftUI
import Testing
@testable import NamusKitUI

struct IndicatorDotTests {
    @Test("An active dot is filled in its tone's text colour; an inactive one is a ring in the icon colour",
          arguments: Tone.allCases)
    func look(tone: Tone) {
        let palette = Theme.glass.palette(for: .light)
        let active = IndicatorDotLook(isActive: true, tone: tone, in: palette)
        #expect(active.fill == palette[tone].text)
        #expect(active.ring == nil)
        let inactive = IndicatorDotLook(isActive: false, tone: tone, in: palette)
        #expect(inactive.fill == nil)
        #expect(inactive.ring == palette.icon)
    }

    /// An online dot in success's fill, a vivid green, read 1.9:1 on white: too faint for a mark that carries meaning.
    @Test("Active or not, a dot shows on every surface, for every brand and appearance")
    func dotsShow() {
        for testCase in ContrastCases.cases {
            for tone in Tone.allCases {
                for isActive in [true, false] {
                    let look = IndicatorDotLook(isActive: isActive, tone: tone, in: testCase.palette)
                    let colour = look.fill ?? look.ring
                    for surface in testCase.surfaces {
                        let ratio = colour?.contrastRatio(with: surface) ?? 0
                        #expect(
                            testCase.nonText.isMet(by: ratio),
                            "\(testCase.name), \(tone), active: \(isActive), on \(surface): \(ratio)"
                        )
                    }
                }
            }
        }
    }

    @Test("A dot grows with the text up to twice its size, and never shrinks", arguments: IndicatorDot.Size.allCases)
    func growth(size: IndicatorDot.Size) {
        #expect(IndicatorDotMetrics.diameter(size, textScale: 1) == size.diameter)
        #expect(IndicatorDotMetrics.diameter(size, textScale: 0.8) == size.diameter)
        #expect(IndicatorDotMetrics.diameter(size, textScale: 1.5) == (size.diameter * 1.5).rounded())
        #expect(IndicatorDotMetrics.diameter(size, textScale: 3.1) == size.diameter * 2)
    }

    @Test("Sizes go from small to large")
    func sizes() {
        let diameters = IndicatorDot.Size.allCases.map(\.diameter)
        #expect(diameters == diameters.sorted())
        #expect(Set(diameters).count == diameters.count)
    }

    @Test("A ring is at least a point wide, and as wide as the theme's edges on controls where they're wider")
    func ringWidth() {
        #expect(IndicatorDotMetrics.ringWidth(Theme.glass.borders) == .thin)
        #expect(IndicatorDotMetrics.ringWidth(Theme.outlined.borders) == .thin)
        #expect(IndicatorDotMetrics.ringWidth(Theme.highContrast.borders) == .thick)
    }
}

struct IndicatorDotAccessibilityTests {
    @Test("VoiceOver skips it, since the view it marks says what it means")
    func hidden() {
        #expect(IndicatorDot.accessibility.isHidden)
        #expect(!IndicatorDot.accessibility.isControl)
    }
}
