import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The theme reaches views through the environment. Each test renders a small view tree once, off screen, with a
/// probe that records what it was given.
@MainActor
struct ThemeEnvironmentTests {
    @Test("A view gets the theme installed above it")
    func propagates() {
        let theme = Theme(brand: Brand(accent: 0x84CC16))
        let probe = Probe()
        render(ProbeView(probe: probe).theme(theme))
        #expect(probe.theme == theme)
    }

    @Test("Without a theme, a view gets the glass one")
    func defaultsToStandard() {
        let probe = Probe()
        render(ProbeView(probe: probe))
        #expect(probe.theme == Theme.glass)
    }

    @Test("The nearest theme wins, and only below it")
    func nearestWins() {
        let outer = Theme(brand: Brand(accent: 0x84CC16))
        let inner = Theme(brand: Brand(accent: 0x6B4FD8))
        let outside = Probe()
        let inside = Probe()
        render(
            VStack {
                ProbeView(probe: outside)
                ProbeView(probe: inside).theme(inner)
            }
            .theme(outer)
        )
        #expect(outside.theme == outer)
        #expect(inside.theme == inner)
    }

    @Test("The theme reaches overlays and backgrounds")
    func reachesDecorations() {
        let theme = Theme(brand: Brand(accent: 0x1D7F8C))
        let overlay = Probe()
        let background = Probe()
        render(
            Color.clear
                .frame(width: 10, height: 10)
                .overlay { ProbeView(probe: overlay) }
                .background { ProbeView(probe: background) }
                .theme(theme)
        )
        #expect(overlay.theme == theme)
        #expect(background.theme == theme)
    }

    @Test("The root makes the brand's body font the default")
    func bodyFont() {
        let theme = Theme(brand: Brand(accent: 0x007AFF, typography: Typography(fontFamily: "Avenir Next")))
        let probe = Probe()
        render(ProbeView(probe: probe).theme(theme))
        #expect(probe.font == theme.bodyFont)
    }

    /// The system draws a tab bar's selected tab, links and toggles in this tint, so the theme reaches them with no
    /// modifier of its own: a tab bar needs nothing more than the theme installed above it.
    @Test("The root tints the system's controls in the accent's text colour, which reads on every surface")
    func tint() throws {
        let palette = Theme.solid.palette(for: .light)
        let swatch = Rectangle()
            .fill(.tint)
            .frame(width: 8, height: 8)
            .theme(.solid)
            .environment(\.colorScheme, .light)
        let pixels = try #require(OffscreenDrawing.image(of: swatch, scale: 2).flatMap(Pixels.init))
        #expect(pixels.shows(palette.accent.text, column: 8, row: 8))
    }

    @Test("A theme installed again hands down the very same font")
    func stableFont() {
        let theme = Theme(brand: Brand(accent: 0x007AFF, typography: Typography(design: .serif)))
        let first = Probe()
        let second = Probe()
        render(ProbeView(probe: first).theme(theme))
        render(ProbeView(probe: second).theme(theme))
        #expect(first.font == second.font)
        #expect(first.font == theme.bodyFont)
    }

    /// The documented way to animate: `withAnimation(theme.motion.animation(.standard))` on the resolved theme.
    @Test("With Reduce Motion on, the resolved theme an app reads moves in the reduced style")
    func resolvedMotion() throws {
        let probe = Probe()
        render(ProbeView(probe: probe).theme(.immersive).environment(\._accessibilityReduceMotion, true))
        let resolved = try #require(probe.resolved)
        #expect(resolved.theme.motion == .expressive)
        #expect(resolved.motion == .reduced)
        #expect(resolved.motion.animation(.standard) == Theme.MotionStyle.reduced.animation(.standard))
    }

    @Test("At an accessibility text size with Increase Contrast, the resolved theme loosens space and adds edges")
    func resolvedSpacingAndEdges() throws {
        var theme = Theme.glass
        theme.density = .compact
        let probe = Probe()
        render(
            ProbeView(probe: probe)
                .theme(theme)
                .environment(\.dynamicTypeSize, .accessibility1)
                .environment(\._colorSchemeContrast, .increased)
        )
        let resolved = try #require(probe.resolved)
        #expect(resolved.density == .regular)
        #expect(resolved.spacing == Theme.Density.regular.spacing)
        #expect(resolved.spacing != theme.spacing)
        #expect(resolved.borders.interactive >= .thin)
        #expect(resolved.borders.outlinesSelection)
        #expect(resolved.stacksContent)
    }

    /// The theme read Increase Contrast, Reduce Transparency, Reduce Motion, Differentiate Without Color and Dynamic
    /// Type, but never Button Shapes, so text and borderless icon buttons showed no shape with it on.
    @Test("With Button Shapes on, the resolved theme an app reads gives everything people act on an edge")
    func resolvedButtonShapes() throws {
        let probe = Probe()
        render(ProbeView(probe: probe).theme(.glass).environment(\._accessibilityShowButtonShapes, true))
        let resolved = try #require(probe.resolved)
        #expect(resolved.theme.borders.interactive == .none)
        #expect(resolved.borders.interactive >= .thin)
    }

    @Test("With no setting on, the resolved theme an app reads is the theme as made")
    func resolvedDefaults() throws {
        let probe = Probe()
        render(ProbeView(probe: probe).theme(.outlined))
        let resolved = try #require(probe.resolved)
        #expect(resolved.theme == Theme.outlined)
        #expect(resolved.motion == Theme.outlined.motion)
        #expect(resolved.spacing == Theme.outlined.spacing)
        #expect(resolved.borders == Theme.outlined.borders)
    }

    private func render(_ view: some View) {
        let renderer = ImageRenderer(content: view)
        _ = renderer.cgImage
    }
}

/// What a probe view was given.
@MainActor
private final class Probe {
    var theme: Theme?
    var resolved: ResolvedTheme?
    var font: Font?
}

private struct ProbeView: View {
    let probe: Probe

    @Environment(\.theme) private var theme
    @Environment(\.resolvedTheme) private var resolved
    @Environment(\.font) private var font

    var body: some View {
        Text(verbatim: record())
    }

    /// Records what the view was given, and returns its text.
    private func record() -> String {
        probe.theme = theme
        probe.resolved = resolved
        probe.font = font
        return "Probe"
    }
}
