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

    @Test("An icon without a name is hidden from VoiceOver; a named one is read by its name, as an image")
    func accessibility() {
        #expect(Icon(systemImage: "chevron.right").accessibility == .hidden)
        let named = [
            Icon("Verified", systemImage: "checkmark.seal.fill"),
            Icon(Text(verbatim: "Verified"), systemImage: "checkmark.seal.fill", coloring: .accent),
            Icon(String("Verified"), systemImage: "checkmark.seal.fill"),
            Icon(LocalizedStringResource("Verified"), systemImage: "checkmark.seal.fill")
        ]
        for icon in named {
            #expect(icon.accessibility.spokenLabel == "Verified")
            #expect(icon.accessibility.traits == .isImage)
            #expect(!icon.accessibility.isHidden)
            #expect(!icon.accessibility.isControl)
        }
    }
}
