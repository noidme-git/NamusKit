import SwiftUI
import Testing
@testable import NamusKitUI

/// A watermark: its copies cover the whole view at its angle, its colours come from the theme, and VoiceOver skips
/// it.
struct WatermarkTests {
    @Test("The copies reach past every corner of the view, whatever its shape", arguments: [
        CGSize(width: 100, height: 80), CGSize(width: 390, height: 120), CGSize(width: 60, height: 600)
    ])
    func covers(size: CGSize) {
        let tile = CGSize(width: 40, height: 10)
        let spacing: CGFloat = 32
        let points = WatermarkLayout.positions(tile: tile, spacing: spacing, covering: size)
        let reach = (size.width * size.width + size.height * size.height).squareRoot() / 2
        // The view's corners are within `reach` of its middle at any angle, so the copies must span that far.
        #expect((points.map(\.x).max() ?? 0) >= reach)
        #expect((points.map(\.x).min() ?? 0) <= -reach + tile.width)
        #expect((points.map(\.y).max() ?? 0) >= reach - tile.height - spacing)
        #expect((points.map(\.y).min() ?? 0) <= -reach + tile.height + spacing)
    }

    /// The test compared the palettes, never `WatermarkLook`: swapping its ink and edge still passed.
    @Test("The mark is faint, at an angle, a light ink with a dark edge from the theme's palettes",
          arguments: Theme.Family.allCases)
    @MainActor
    func look(family: Theme.Family) {
        #expect(WatermarkLayout.angle.degrees != 0)
        for contrast in [ColorSchemeContrast.standard, .increased] {
            let settings = AccessibilityPreferences(contrast: contrast)
            let look = WatermarkLook(ResolvedTheme(theme: family.theme, settings: settings))
            let dark = family.theme.palette(for: Appearance(colorScheme: .dark, contrast: contrast))
            let light = family.theme.palette(for: Appearance(colorScheme: .light, contrast: contrast))
            #expect(look.ink == dark.primaryText && look.edge == light.primaryText)
            #expect(look.ink.relativeLuminance > look.edge.relativeLuminance, "the ink is lighter than its edge")
        }
        #expect(WatermarkLayout.accessibility == .hidden)
    }

    /// The opacity and the edge's blur were the kit's own: no theme or part of an app could change them.
    @Test(
        "Without tokens the mark is 22% opaque with a 1-point edge; its tokens set both, the same at every density",
        arguments: Theme.Density.allCases
    )
    func tokens(density: Theme.Density) {
        func metrics(_ tokens: WatermarkTokens) -> WatermarkMetrics {
            var theme = Theme.solid
            theme.density = density
            theme.components.watermark = tokens
            return WatermarkMetrics(ComponentTokensTests.resolved(theme).components.watermark)
        }
        let standard = metrics(WatermarkTokens())
        #expect(standard.opacity == 0.22 && standard.edgeBlur == 1)
        let custom = metrics(WatermarkTokens(opacity: 0.4, edgeBlur: 2))
        #expect(custom.opacity == 0.4 && custom.edgeBlur == 2)
    }

    @Test("An opacity is kept from 0 to 1, as the kit keeps every share", arguments: [
        (1.6, 1), (-0.5, 0), (Double.nan, 1)
    ] as [(Double, Double)])
    func opacityFloor(token: Double, opacity: Double) {
        #expect(WatermarkMetrics(WatermarkTokens(opacity: token)).opacity == opacity)
    }

    @Test("A blur never goes below 0, as the kit keeps every length", arguments: [
        (-2, 0), (CGFloat.nan, 0), (3, 3)
    ] as [(CGFloat, CGFloat)])
    func edgeBlurFloor(token: CGFloat, edgeBlur: CGFloat) {
        #expect(WatermarkMetrics(WatermarkTokens(edgeBlur: token)).edgeBlur == edgeBlur)
    }

    /// A part of an app's tokens reach the mark where it's drawn, through the environment: its ink is theirs.
    @Test("A mark is drawn faint by default, solid at an opacity of 1, and not at all at 0")
    @MainActor
    func drawnOpacity() throws {
        func strongestInk(_ tokens: WatermarkTokens) throws -> UInt8 {
            let pixels = try drawnMark(tokens)
            var strongest: UInt8 = 0
            for row in 0..<pixels.height {
                for column in 0..<pixels.width {
                    strongest = max(strongest, pixels.colour(column: column, row: row).alpha)
                }
            }
            return strongest
        }
        let standard = try strongestInk(WatermarkTokens())
        #expect(standard > 0 && standard < 128, "faint enough to see a photo through: \(standard)")
        #expect(try strongestInk(WatermarkTokens(opacity: 1)) > 250)
        #expect(try strongestInk(WatermarkTokens(opacity: 0)) == 0)
    }

    /// The blur was checked on the metrics alone: had the mark drawn the kit's own blur whatever its tokens said, an
    /// app's blur would have done nothing and every test still passed.
    @Test("A mark's dark edge spreads past its ink as far as its tokens' blur, and stays under it at no blur")
    @MainActor
    func drawnEdgeBlur() throws {
        func coveredPixels(_ tokens: WatermarkTokens) throws -> Int {
            let pixels = try drawnMark(tokens)
            return (0..<pixels.height).reduce(0) { total, row in
                total + (0..<pixels.width).count { column in pixels.colour(column: column, row: row).alpha > 0 }
            }
        }
        let sharp = try coveredPixels(WatermarkTokens(opacity: 1, edgeBlur: 0))
        let blurred = try coveredPixels(WatermarkTokens(opacity: 1, edgeBlur: 6))
        #expect(sharp > 0)
        #expect(blurred > sharp * 3 / 2, "a 6-point edge covers \(blurred) pixels, none \(sharp)")
    }

    /// The mark drawn with `tokens` on a clear view, so all that's drawn is the mark.
    @MainActor
    private func drawnMark(_ tokens: WatermarkTokens) throws -> Pixels {
        let marked = Color.clear
            .frame(width: 160, height: 120)
            .watermark("member-4821")
            .componentTokens(\.watermark, tokens)
            .theme(.solid)
        return try #require(OffscreenDrawing.image(of: marked, scale: 1).flatMap(Pixels.init))
    }
}
