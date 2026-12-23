import SwiftUI
import Testing
@testable import NamusKitUI

/// The kit's previews and samples force settings on through its own seam, never SwiftUI's underscored keys, and the
/// theme reads a forced setting as it reads the system's.
@MainActor
struct ForcedAccessibilityTests {
    @Test("A setting forced on reads as on, and the others stay as the system has them")
    func forcedSettingReadsAsOn() {
        var environment = EnvironmentValues()
        let system = AccessibilityPreferences(environment)
        #expect(!system.differentiatesWithoutColor && !system.reducesMotion && !system.reducesTransparency)
        environment.forcedAccessibility = .differentiatesWithoutColor
        let forced = AccessibilityPreferences(environment)
        #expect(forced.differentiatesWithoutColor)
        #expect(!forced.reducesMotion && !forced.reducesTransparency)
        environment.forcedAccessibility = [.reducesMotion, .reducesTransparency]
        let both = AccessibilityPreferences(environment)
        #expect(both.reducesMotion && both.reducesTransparency)
        #expect(!both.differentiatesWithoutColor)
    }

    @Test("Increase Contrast forced on reads as increased contrast, for the theme's settings and its colours alike")
    func forcedContrast() {
        var environment = EnvironmentValues()
        environment.colorScheme = .dark
        #expect(!AccessibilityPreferences(environment).increasesContrast)
        #expect(Appearance(environment) == .dark)
        environment.forcedAccessibility = .increasesContrast
        #expect(AccessibilityPreferences(environment).increasesContrast)
        #expect(Appearance(environment) == Appearance(colorScheme: .dark, contrast: .increased))
    }

    @Test("Button Shapes forced on reads as on, and the theme's edges answer it")
    func forcedButtonShapes() {
        var environment = EnvironmentValues()
        #expect(!AccessibilityPreferences(environment).showsButtonShapes)
        environment.forcedAccessibility = .showsButtonShapes
        let settings = AccessibilityPreferences(environment)
        #expect(settings.showsButtonShapes)
        #expect(!settings.increasesContrast && !settings.differentiatesWithoutColor)
        #expect(environment.resolvedTheme.borders.marksBorderlessControls)
    }

    @Test("Forced further down adds to what's forced further up, and the theme below answers both")
    func forcingAdds() throws {
        let probe = ResolvedThemeProbe()
        render(
            ResolvedThemeProbeView(probe: probe)
                .forcingAccessibility(.differentiatesWithoutColor)
                .forcingAccessibility(.reducesMotion)
                .theme(.solid)
        )
        let resolved = try #require(probe.resolved)
        #expect(resolved.settings.differentiatesWithoutColor)
        #expect(resolved.borders.outlinesSelection, "selection is outlined as well as coloured")
        #expect(resolved.motion == .reduced)
    }

    private func render(_ view: some View) {
        _ = ImageRenderer(content: view).cgImage
    }
}

/// What a probe view was given.
@MainActor
private final class ResolvedThemeProbe {
    var resolved: ResolvedTheme?
}

/// Records the resolved theme it's drawn with.
private struct ResolvedThemeProbeView: View {
    let probe: ResolvedThemeProbe

    @Environment(\.resolvedTheme) private var resolved

    var body: some View {
        Text(verbatim: record())
    }

    private func record() -> String {
        probe.resolved = resolved
        return "probe"
    }
}
