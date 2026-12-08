import SwiftUI
import Testing
@testable import NamusKitUI

struct GlassSurfaceStyleTests {
    @Test("Regular glass is plain; clear glass is dimmed by Apple's 35%")
    func presets() {
        #expect(GlassSurfaceStyle.regular.isClear == false)
        #expect(GlassSurfaceStyle.regular.tint == nil)
        #expect(GlassSurfaceStyle.regular.isInteractive == false)
        #expect(GlassSurfaceStyle.regular.dimming == 0)
        #expect(GlassSurfaceStyle.clear.isClear)
        #expect(GlassSurfaceStyle.clear.dimming == 0.35)
    }

    @Test("Each builder changes one thing and leaves the original as it was")
    func builders() {
        let tinted = GlassSurfaceStyle.regular.tinted()
        #expect(tinted.tint == .accent)
        #expect(GlassSurfaceStyle.regular.tinted(.danger).tint == .danger)
        #expect(GlassSurfaceStyle.regular.tint == nil)
        #expect(GlassSurfaceStyle.clear.interactive().isInteractive)
        #expect(GlassSurfaceStyle.clear.interactive().interactive(false).isInteractive == false)
        #expect(GlassSurfaceStyle.clear.dimmed(0.55).dimming == 0.55)
        #expect(GlassSurfaceStyle.clear.dimmed(0.55).isClear)
    }

    @Test("Dimming is kept between 0 and 1", arguments: [(1.5, 1), (-0.2, 0), (0.45, 0.45)] as [(Double, Double)])
    func dimmingIsClamped(requested: Double, kept: Double) {
        #expect(GlassSurfaceStyle.regular.dimmed(requested).dimming == kept)
    }

    /// A style, the settings it's drawn with, and what it draws.
    struct RenderingCase {
        var style: GlassSurfaceStyle
        var reduceTransparency = false
        var contrast = ColorSchemeContrast.standard
        var rendering: GlassSurfaceStyle.Rendering
    }

    @Test("Glass follows Reduce Transparency and Increase Contrast", arguments: [
        RenderingCase(style: .regular, rendering: .glass(isClear: false, dimming: 0)),
        RenderingCase(style: .clear, rendering: .glass(isClear: true, dimming: 0.35)),
        RenderingCase(style: .clear.dimmed(0.55), rendering: .glass(isClear: true, dimming: 0.55)),
        RenderingCase(style: .regular.dimmed(0.2), rendering: .glass(isClear: false, dimming: 0.2)),
        RenderingCase(style: .clear, contrast: .increased, rendering: .glass(isClear: false, dimming: 0)),
        RenderingCase(style: .regular, contrast: .increased, rendering: .glass(isClear: false, dimming: 0)),
        RenderingCase(style: .regular, reduceTransparency: true, rendering: .solid),
        RenderingCase(style: .clear, reduceTransparency: true, rendering: .solid),
        RenderingCase(style: .clear, reduceTransparency: true, contrast: .increased, rendering: .solid),
        RenderingCase(style: .regular.tinted().interactive(), reduceTransparency: true, rendering: .solid)
    ])
    func rendering(of testCase: RenderingCase) {
        let rendering = testCase.style.rendering(
            reduceTransparency: testCase.reduceTransparency,
            contrast: testCase.contrast
        )
        #expect(rendering == testCase.rendering)
    }

    @Test("Only glass lays its dimming beneath it")
    func renderingDimming() {
        #expect(GlassSurfaceStyle.Rendering.glass(isClear: true, dimming: 0.35).dimming == 0.35)
        #expect(GlassSurfaceStyle.Rendering.solid.dimming == 0)
    }
}
