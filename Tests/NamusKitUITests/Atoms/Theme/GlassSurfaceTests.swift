import SwiftUI
import Testing
@testable import NamusKitUI

struct GlassSurfaceTests {
    /// Clear glass was dimmed by Apple's 35%, under which white words on a white picture read at 2.4:1.
    @Test("Regular glass is plain; clear glass is dimmed 54%, as far as white words need on the brightest picture")
    func presets() {
        #expect(GlassSurface.regular.isClear == false)
        #expect(GlassSurface.regular.tint == nil)
        #expect(GlassSurface.regular.isInteractive == false)
        #expect(GlassSurface.regular.dimming == 0)
        #expect(GlassSurface.clear.isClear)
        #expect(GlassSurface.clear.dimming == 0.54)
    }

    @Test("Each builder changes one thing and leaves the original as it was")
    func builders() {
        let tinted = GlassSurface.regular.tinted()
        #expect(tinted.tint == .accent)
        #expect(GlassSurface.regular.tinted(.danger).tint == .danger)
        #expect(GlassSurface.regular.tint == nil)
        #expect(GlassSurface.clear.interactive().isInteractive)
        #expect(GlassSurface.clear.interactive().interactive(false).isInteractive == false)
        #expect(GlassSurface.clear.dimmed(0.55).dimming == 0.55)
        #expect(GlassSurface.clear.dimmed(0.55).isClear)
    }

    @Test("Dimming is kept between 0 and 1", arguments: [(1.5, 1), (-0.2, 0), (0.45, 0.45)] as [(Double, Double)])
    func dimmingIsClamped(requested: Double, kept: Double) {
        #expect(GlassSurface.regular.dimmed(requested).dimming == kept)
    }

    /// A glass, the settings it's drawn with, and what it draws.
    struct RenderingCase {
        var glass: GlassSurface
        var reduceTransparency = false
        var contrast = ColorSchemeContrast.standard
        var rendering: GlassSurface.Rendering
    }

    @Test("Glass follows Reduce Transparency and Increase Contrast", arguments: [
        RenderingCase(glass: .regular, rendering: .glass(isClear: false, dimming: 0)),
        RenderingCase(glass: .clear, rendering: .glass(isClear: true, dimming: 0.54)),
        RenderingCase(glass: .clear.dimmed(0.55), rendering: .glass(isClear: true, dimming: 0.55)),
        RenderingCase(glass: .regular.dimmed(0.2), rendering: .glass(isClear: false, dimming: 0.2)),
        RenderingCase(glass: .clear, contrast: .increased, rendering: .glass(isClear: false, dimming: 0)),
        RenderingCase(glass: .regular, contrast: .increased, rendering: .glass(isClear: false, dimming: 0)),
        RenderingCase(glass: .regular, reduceTransparency: true, rendering: .solid),
        RenderingCase(glass: .clear, reduceTransparency: true, rendering: .solid),
        RenderingCase(glass: .clear, reduceTransparency: true, contrast: .increased, rendering: .solid),
        RenderingCase(glass: .regular.tinted().interactive(), reduceTransparency: true, rendering: .solid)
    ])
    func rendering(of testCase: RenderingCase) {
        let rendering = testCase.glass.rendering(
            reduceTransparency: testCase.reduceTransparency,
            contrast: testCase.contrast
        )
        #expect(rendering == testCase.rendering)
    }

    @Test("Only glass lays its dimming beneath it")
    func renderingDimming() {
        #expect(GlassSurface.Rendering.glass(isClear: true, dimming: 0.35).dimming == 0.35)
        #expect(GlassSurface.Rendering.solid.dimming == 0)
    }

    /// Worked out from WCAG's luminance, each target with the palettes' margin: white over white under black at 54%
    /// reads 4.61:1 and at 53% 4.42:1; at 66% 7.23:1 and at 65% 7.00:1; at 43% 3.15:1 and at 42% 3.03:1.
    @Test("White needs the brightest picture dimmed 54% to read as text, 66% as enhanced text, 43% as a mark")
    func dimmingForWhite() {
        #expect(GlassSurface.dimming(forWhiteReaching: .text) == 0.54)
        #expect(GlassSurface.dimming(forWhiteReaching: .enhancedText) == 0.66)
        #expect(GlassSurface.dimming(forWhiteReaching: .nonText) == 0.43)
        #expect(GlassSurface.brightestPicture(dimmedBy: 0) == .white)
        #expect(GlassSurface.brightestPicture(dimmedBy: 1) == .black)
    }
}
