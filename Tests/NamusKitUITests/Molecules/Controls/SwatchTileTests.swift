import CoreGraphics
import Testing
@testable import NamusKitUI

/// How wide a swatch picker's tile is as text grows: its face stops growing at half as large again, its words don't.
@MainActor
struct SwatchTileTests {
    /// The side of a 72-point tile's swatch, its ring included, in the solid theme, while text is drawn at `textScale`.
    static func swatchSide(_ textScale: CGFloat) -> CGFloat {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        return SwatchMetrics(
            baseSide: 72,
            textScale: textScale,
            borders: theme.borders,
            spacing: theme.spacing,
            displayScale: 2
        ).side
    }

    /// At the largest text sizes the tile kept its face's width, about 116 points, while its name grew to about 53
    /// points a line, so "Black" broke as "Blac" over "k", and a price broke inside its number.
    @Test("A tile keeps its swatch's width until the text outgrows the face, then widens as far as the text")
    func width() {
        for textScale: CGFloat in [1, 1.5] {
            let width = SwatchTileLook.width(baseSide: 72, textScale: textScale, swatchSide: Self.swatchSide(textScale))
            #expect(width == Self.swatchSide(textScale), "the face grows with the text this far: \(textScale)")
        }
        #expect(Self.swatchSide(3) < 130, "the face stops at half as large again, 108 points, and its ring")
        #expect(SwatchTileLook.width(baseSide: 72, textScale: 3, swatchSide: Self.swatchSide(3)) == 216)
        let smaller = SwatchTileLook.width(baseSide: 72, textScale: 0.8, swatchSide: Self.swatchSide(0.8))
        #expect(smaller == Self.swatchSide(1), "never below its size at the default text size")
    }
}
