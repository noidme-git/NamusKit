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
        arguments: Theme.Family.allCases, Appearance.allCases
    )
    func contrast(family: Theme.Family, appearance: Appearance) throws {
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
        // Each way of naming it, with the name VoiceOver reads.
        let named = [
            (Icon("Verified", systemImage: "checkmark.seal.fill"), Text("Verified")),
            (
                Icon(Text(verbatim: "Verified"), systemImage: "checkmark.seal.fill", coloring: .accent),
                Text(verbatim: "Verified")
            ),
            (Icon(String("Verified"), systemImage: "checkmark.seal.fill"), Text(String("Verified"))),
            (
                Icon(LocalizedStringResource("Verified"), systemImage: "checkmark.seal.fill"),
                Text(LocalizedStringResource("Verified"))
            )
        ]
        for (icon, name) in named {
            #expect(icon.accessibility.label == .words(.given(name)))
            #expect(icon.accessibility.traits == .isImage)
            #expect(!icon.accessibility.isHidden)
            #expect(!icon.accessibility.isControl)
        }
    }

    @Test("VoiceOver reads a named icon's name as an image, and skips a decorative one")
    func reading() {
        let named = Icon(Text(verbatim: "Verified"), systemImage: "checkmark.seal.fill")
        #expect(named.accessibility == .reading(.given(Text(verbatim: "Verified")), traits: .isImage))
        #expect(named.accessibility.element == .ignoringParts)
        #expect(Icon(systemImage: "chevron.right").accessibility == .hidden)
    }

    @Test("An icon grows with its text at every text size")
    func textSizes() {
        #expect(IconMetrics.anyTextSize.upperBound == .accessibility5)
        #expect(IconMetrics.anyTextSize.lowerBound == DynamicTypeSize.allCases.first)
        #expect(IconMetrics.anyTextSize.upperBound == DynamicTypeSize.allCases.last)
    }

    /// The test only checked the enumeration, never that the doubled glyph draws a second copy.
    @Test("A doubled glyph draws the symbol twice, the second copy part of its width after the first")
    func doubledGlyph() throws {
        #expect(Icon.Glyph.doubled("checkmark").isDoubled && !Icon.Glyph.symbol("clock").isDoubled)
        #expect(Icon.Glyph.doubled("checkmark").systemImage == "checkmark")
        func drawn(_ glyph: Icon.Glyph) throws -> Pixels {
            let icon = Icon(name: nil, glyph: glyph, coloring: .neutral, textStyle: .largeTitle).theme(.solid)
            let image = try #require(OffscreenDrawing.image(of: icon))
            return try #require(Pixels(image))
        }
        let single = try drawn(.symbol("checkmark"))
        let doubled = try drawn(.doubled("checkmark"))
        let widening = Double(doubled.width) / Double(single.width)
        #expect(abs(widening - (1 + IconMetrics.doubledOffset)) < 0.08, "\(single.width) to \(doubled.width)")
        #expect(doubled.height == single.height)
        // The second copy draws past where the first one ends.
        let past = doubled.width - single.width
        let pastFirst = PixelFrame(left: single.width, top: 0, width: past, height: doubled.height)
        #expect(doubled.isVisible(inside: pastFirst))
    }

    /// Every icon now lays out its symbol in a stack, which must hand on the symbol's baseline as the bare image did.
    @Test("An icon beside text sits on the text's baseline as the bare symbol does, drawn once or twice")
    func baseline() throws {
        func rows(_ mark: some View) throws -> [Int] {
            let line = HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(verbatim: "Hg").font(.largeTitle).foregroundStyle(.clear)
                mark
            }
            .theme(.solid)
            let image = try #require(OffscreenDrawing.image(of: line))
            return try #require(Pixels(image)).visibleRows
        }
        let bare = try rows(Image(systemName: "checkmark").font(.caption))
        #expect(!bare.isEmpty)
        #expect(try rows(Icon(systemImage: "checkmark").font(.caption)) == bare)
        let doubled = Icon(name: nil, glyph: .doubled("checkmark"), coloring: .neutral, textStyle: nil)
        #expect(try rows(doubled.font(.caption)) == bare)
    }

    @Test("An icon is sized to its own text style, or to the font around it without one")
    func sizing() {
        #expect(Icon(systemImage: "wifi", textStyle: .title).sizingTextStyle == .title)
        #expect(Icon(systemImage: "wifi").sizingTextStyle == nil)
    }
}
