import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct IconTests {
    @Test("A neutral icon takes the palette's colour for marks, a toned one its tone's text, an inherited one none")
    func colouring() {
        let palette = Theme.glass.palette(for: .light)
        #expect(Icon.Coloring.neutral.color(in: palette) == palette.icon)
        for tone in Tone.allCases {
            #expect(Icon.Coloring.tone(tone).color(in: palette) == palette[tone].text)
        }
        #expect(Icon.Coloring.inherited.color(in: palette) == nil)
    }

    @Test("The tone shorthands are the tones")
    func shorthands() {
        #expect(Icon.Coloring.accent == .tone(.accent))
        #expect(Icon.Coloring.success == .tone(.success))
        #expect(Icon.Coloring.warning == .tone(.warning))
        #expect(Icon.Coloring.danger == .tone(.danger))
    }

    @Test(
        "A toned icon reads as text, and a neutral one as a mark, in every theme and appearance",
        arguments: ThemeFamily.allCases, Appearance.allCases
    )
    func contrast(family: ThemeFamily, appearance: Appearance) throws {
        let palette = family.theme(brand: Brand(accent: 0x6B4FD8, tintsSurfaces: true)).palette(for: appearance)
        let check = ContrastCases.Case(palette: palette, appearance: appearance, name: "\(family), \(appearance)")
        let neutral = try #require(Icon.Coloring.neutral.color(in: palette))
        for surface in check.surfaces {
            #expect(check.nonText.isMet(by: neutral.contrastRatio(with: surface)), "\(check.name)")
            for tone in Tone.allCases {
                let toned = try #require(Icon.Coloring.tone(tone).color(in: palette))
                #expect(check.text.isMet(by: toned.contrastRatio(with: surface)), "\(tone) in \(check.name)")
            }
        }
    }

    @Test("An icon without a name is hidden from VoiceOver; a named one isn't")
    func accessibility() {
        #expect(Icon(systemImage: "chevron.right").isDecorative)
        #expect(!Icon("Verified", systemImage: "checkmark.seal.fill").isDecorative)
        #expect(!Icon(Text(verbatim: "Verified"), systemImage: "checkmark.seal.fill", coloring: .accent).isDecorative)
        #expect(!Icon(String("Verified"), systemImage: "checkmark.seal.fill").isDecorative)
    }

    @Test("VoiceOver reads a named icon's name as an image, and skips a decorative one")
    func reading() {
        let named = Icon(Text(verbatim: "Verified"), systemImage: "checkmark.seal.fill")
        #expect(named.reading == AccessibilityReading(label: .given(Text(verbatim: "Verified")), traits: .isImage))
        #expect(Icon(systemImage: "chevron.right").reading == .hidden)
        #expect(Icon(systemImage: "wifi").filled(fill: .accent).reading == .hidden)
    }

    @Test(
        "A filled icon's glyph reads on its tone's fill, in every theme and appearance",
        arguments: ThemeFamily.allCases, Appearance.allCases
    )
    func filledContrast(family: ThemeFamily, appearance: Appearance) throws {
        let palette = family.theme(brand: Brand(accent: 0xFFD60A, tintsSurfaces: true)).palette(for: appearance)
        let needed: ContrastRequirement = appearance.isIncreasedContrast ? .enhancedLargeText : .nonText
        for tone in Tone.allCases {
            let style = IconStyle(coloring: .neutral, tone: tone, in: palette)
            let glyph = try #require(style.glyph)
            let fill = try #require(style.fill)
            #expect(glyph == palette[tone].onFill && fill == palette[tone].fill)
            #expect(needed.isMet(by: glyph.contrastRatio(with: fill)), "\(family), \(tone), \(appearance)")
        }
        let plain = IconStyle(coloring: .accent, tone: nil, in: palette)
        #expect(plain.glyph == palette.accent.text && plain.fill == nil)
    }

    @Test("A filled icon is its text's size with a margin, and grows with the text only up to about twice that")
    func filledSize() {
        let side = IconMetrics.filledSide(textStyle: .body, textScale: 1)
        #expect(side == (Typography.pointSize(of: .body) * 1.7).rounded())
        #expect(IconMetrics.filledSide(textStyle: .body, textScale: 2) > side)
        #expect(IconMetrics.filledSide(textStyle: .body, textScale: 0.8) == side)
        #expect(IconMetrics.filledGrowth == .twice)
        #expect(IconMetrics.filledTextSizes.upperBound == .accessibility2)
        #expect(IconMetrics.anyTextSize.upperBound == .accessibility5)
        #expect(IconMetrics.anyTextSize.lowerBound == DynamicTypeSize.allCases.first)
        #expect(IconMetrics.anyTextSize.upperBound == DynamicTypeSize.allCases.last)
    }

    @Test("A filled icon sits on a circle, or on a square with the theme's small corners")
    func filledShape() {
        for corners in [Theme.Corners.sharp, .rounded, .round] {
            #expect(IconMetrics.shape(.circle, corners: corners) == .circle)
            #expect(IconMetrics.shape(.roundedSquare, corners: corners) == .roundedRectangle(radius: corners.small))
        }
    }

    @Test("A doubled glyph draws one symbol twice, as one mark")
    func doubledGlyph() {
        #expect(Icon.Glyph.doubled("checkmark").isDoubled)
        #expect(Icon.Glyph.doubled("checkmark").systemImage == "checkmark")
        #expect(!Icon.Glyph.symbol("clock").isDoubled)
        #expect(IconMetrics.doubledOffset > 0 && IconMetrics.doubledOffset < 1)
    }
}
