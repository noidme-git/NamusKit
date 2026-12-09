import SwiftUI
import Testing
@testable import NamusKitUI

struct LegibilityScrimTests {
    /// The brightest picture is white, so text that reads there reads on any picture.
    private static let pictures: [SRGBColor] = [.white, 0xFFD60A, 0x84CC16, 0x87CEEB, 0x808080, .black]

    @Test("At its strongest, white text on the scrim reads at AA on any picture; a step lighter, not on white")
    func standardStrength() {
        let opacity = LegibilityScrimLook.standardOpacity
        let target = ContrastRequirement.text.minimumRatio + PaletteGenerator.margin
        for picture in Self.pictures {
            let backdrop = SRGBColor.black.composited(over: picture, opacity: opacity)
            #expect(SRGBColor.white.contrastRatio(with: backdrop) >= target, "\(picture)")
        }
        let lighter = LegibilityScrimLook.backdrop(opacity: opacity - LegibilityScrimLook.opacityStep)
        #expect(SRGBColor.white.contrastRatio(with: lighter) < target)
    }

    @Test("With Increase Contrast it's darker, and white text reads at AAA on any picture")
    func enhancedStrength() {
        let opacity = LegibilityScrimLook.enhancedOpacity
        let target = ContrastRequirement.enhancedText.minimumRatio + PaletteGenerator.margin
        #expect(opacity > LegibilityScrimLook.standardOpacity)
        for picture in Self.pictures {
            let backdrop = SRGBColor.black.composited(over: picture, opacity: opacity)
            #expect(SRGBColor.white.contrastRatio(with: backdrop) >= target, "\(picture)")
        }
        let lighter = LegibilityScrimLook.backdrop(opacity: opacity - LegibilityScrimLook.opacityStep)
        #expect(SRGBColor.white.contrastRatio(with: lighter) < target)
    }

    /// The high-contrast family promises text at 7:1, yet its scrim gave white text over photos only 4.5:1.
    @Test(
        "Each built-in theme takes the strength its text reads at, AAA with Increase Contrast",
        arguments: Theme.Family.allCases
    )
    func everyTheme(family: Theme.Family) {
        let standard = ResolvedTheme(theme: family.theme, settings: .standard)
        let increased = ResolvedTheme(theme: family.theme, settings: AccessibilityPreferences(contrast: .increased))
        let readsEnhanced = family == .highContrast
        let expected = readsEnhanced ? LegibilityScrimLook.enhancedOpacity : LegibilityScrimLook.standardOpacity
        #expect(LegibilityScrimLook.opacity(in: standard) == expected)
        #expect(LegibilityScrimLook.opacity(in: increased) == LegibilityScrimLook.enhancedOpacity)
    }

    @Test("A theme that dims what's behind its surface over media more darkens the scrim to match")
    func followsTheOverlayDimming() {
        var surfaces = Theme.Surfaces.glass
        surfaces[.overlayOnMedia] = .glass(.clear.dimmed(0.9))
        let theme = ResolvedTheme(theme: Theme(surfaces: surfaces), settings: .standard)
        #expect(LegibilityScrimLook.opacity(in: theme) == 0.9)
        #expect(LegibilityScrimLook.overlayDimming(of: .solid(elevation: 3)) == 0)
        #expect(LegibilityScrimLook.overlayDimming(of: .glass(.clear)) == GlassSurface.clear.dimming)
    }
}

struct LegibilityScrimAccessibilityTests {
    @Test("The scrim is decoration: VoiceOver skips it, and reads only the words on it")
    func hidden() {
        #expect(LegibilityScrimLook.accessibility.isHidden)
        #expect(!LegibilityScrimLook.accessibility.isControl)
    }
}
