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

    typealias Rendering = GlassSurfaceStyle.Rendering

    @Test("Glass follows Reduce Transparency and Increase Contrast", arguments: [
        (GlassSurfaceStyle.regular, false, ColorSchemeContrast.standard, Rendering.glass(isClear: false, dimming: 0)),
        (.clear, false, .standard, .glass(isClear: true, dimming: 0.35)),
        (.clear.dimmed(0.55), false, .standard, .glass(isClear: true, dimming: 0.55)),
        (.regular.dimmed(0.2), false, .standard, .glass(isClear: false, dimming: 0.2)),
        (.clear, false, .increased, .glass(isClear: false, dimming: 0)),
        (.regular, false, .increased, .glass(isClear: false, dimming: 0)),
        (.regular, true, .standard, .solid),
        (.clear, true, .standard, .solid),
        (.clear, true, .increased, .solid),
        (.regular.tinted().interactive(), true, .standard, .solid),
    ] as [(GlassSurfaceStyle, Bool, ColorSchemeContrast, Rendering)])
    func rendering(style: GlassSurfaceStyle, reduceTransparency: Bool, contrast: ColorSchemeContrast, expected: Rendering) {
        #expect(style.rendering(reduceTransparency: reduceTransparency, contrast: contrast) == expected)
    }
}
