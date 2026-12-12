import SwiftUI
import Testing
@testable import NamusKitUI

/// An icon's glyph on a filled circle or rounded square: its colours, its size and shape, and what VoiceOver reads.
@MainActor
struct IconTileTests {
    @Test(
        "A tile's glyph reads on its tone's fill, in every theme and appearance",
        arguments: Theme.Family.allCases, Appearance.allCases
    )
    func toneContrast(family: Theme.Family, appearance: Appearance) {
        let palette = family.theme(brand: Brand(accent: 0xFFD60A, tintsSurfaces: true)).palette(for: appearance)
        let increased = appearance.isIncreasedContrast || family == .highContrast
        let needed: ContrastRequirement = increased ? .enhancedLargeText : .nonText
        for tone in Tone.allCases {
            let colors = IconTileColors(tone: tone, in: palette)
            #expect(colors.glyph == palette[tone].onFill && colors.fill == palette[tone].fill)
            let contrast = colors.glyph.contrastRatio(with: colors.fill)
            #expect(needed.isMet(by: contrast), "\(family), \(tone), \(appearance)")
        }
    }

    @Test("A tile is its text's size with a margin, and grows with the text only up to about twice that")
    func size() {
        let side = IconTileMetrics.side(textStyle: .body, textScale: 1)
        #expect(side == (Typography.pointSize(of: .body) * 1.7).rounded())
        #expect(IconTileMetrics.side(textStyle: .body, textScale: 2) > side)
        #expect(IconTileMetrics.side(textStyle: .body, textScale: 0.8) == side)
        #expect(IconTileMetrics.growth == .twice)
        #expect(IconTileMetrics.textSizes.upperBound == .accessibility2)
    }

    @Test("A tile is a circle, or a square with the theme's small corners")
    func shape() {
        for corners in [Theme.Corners.sharp, .rounded, .round] {
            #expect(IconTileMetrics.shape(.circle, corners: corners) == .circle)
            #expect(IconTileMetrics.shape(.roundedSquare, corners: corners) == .roundedRectangle(radius: corners.small))
        }
    }

    @Test("A tile a component sizes keeps the side and shape it's given, and its glyph follows every text size")
    func componentSized() throws {
        let corners = Theme.Corners.rounded
        let medium = SurfaceShape.roundedRectangle(radius: corners.medium)
        let given = IconTile.Sizing.side(52, shape: medium)
        #expect(given.side == 52)
        #expect(given.shape(corners: corners) == medium, "its own shape, not the tile's small corners")
        #expect(given.textSizes == IconMetrics.anyTextSize, "the component stops the side; the glyph follows the text")
        let fitted = IconTile.Sizing.textStyle(.roundedSquare)
        #expect(fitted.side == nil)
        #expect(fitted.shape(corners: corners) == .roundedRectangle(radius: corners.small))
        #expect(fitted.textSizes == IconTileMetrics.textSizes)
        let icon = Icon(systemImage: "mic.slash.fill", textStyle: .title3)
        let tile = IconTile(icon, fill: .accent, side: 52, shape: .circle)
        let image = try #require(OffscreenDrawing.image(of: tile.theme(.solid), scale: 1))
        #expect(image.width == 52 && image.height == 52, "drawn at the side it's given, not its text style's")
    }

    @Test("A tile whose icon has no text style sizes its glyph and its shape to body; one with a style, to it")
    func sizing() {
        #expect(IconTile(Icon(systemImage: "wifi"), fill: .accent).textStyle == .body)
        #expect(IconTile(Icon(systemImage: "wifi", textStyle: .title), fill: .accent).textStyle == .title)
        let colored = IconTile(Icon(systemImage: "wifi", textStyle: .title), fill: Color.blue, in: .circle)
        #expect(colored.textStyle == .title)
    }

    @Test("VoiceOver reads a tile as its icon: by the icon's name, as an image, and skips one without a name")
    func reading() {
        #expect(IconTile(Icon(systemImage: "wifi"), fill: .accent).accessibility == .hidden)
        let named = IconTile(Icon(Text(verbatim: "Wi-Fi"), systemImage: "wifi"), fill: .accent, in: .circle)
        #expect(named.accessibility == .reading(.given(Text(verbatim: "Wi-Fi")), traits: .isImage))
    }

    /// A light colour the app chose, such as yellow, took a white glyph nobody could read.
    @Test("On a colour the app chose the glyph is white where white reads, and the palette's dark text where not")
    func glyphOnAppColor() {
        let dark = Theme.solid.palette(for: .light).primaryText
        #expect(GlyphOnAppColor.glyph(on: 0x1E3A8A, darkText: dark) == .white)
        #expect(GlyphOnAppColor.glyph(on: 0xFFD60A, darkText: dark) == dark)
        for fill: SRGBColor in [0x1E3A8A, 0xFFD60A, 0xFF3B30, 0x34C759, 0xFF9500, 0xFFFFFF, 0x000000, 0x6B4FD8] {
            let glyph = GlyphOnAppColor.glyph(on: fill, darkText: dark)
            #expect(ContrastRequirement.nonText.isMet(by: glyph.contrastRatio(with: fill)), "\(glyph) on \(fill)")
        }
        let yellow = GlyphOnAppColor(fill: Color(SRGBColor(hex: 0xFFD60A)), darkText: dark)
        #expect(SRGBColor(yellow.resolve(in: EnvironmentValues())) == dark)
    }
}
