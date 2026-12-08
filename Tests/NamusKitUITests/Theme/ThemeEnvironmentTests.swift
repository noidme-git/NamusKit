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

    @Test("Without a theme, a view gets the standard one")
    func defaultsToStandard() {
        let probe = Probe()
        render(ProbeView(probe: probe))
        #expect(probe.theme == Theme.standard)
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

    private func render(_ view: some View) {
        let renderer = ImageRenderer(content: view)
        _ = renderer.cgImage
    }
}

/// What a probe view was given.
@MainActor
private final class Probe {
    var theme: Theme?
    var font: Font?
}

private struct ProbeView: View {
    let probe: Probe

    @Environment(\.theme) private var theme
    @Environment(\.font) private var font

    var body: some View {
        Text(verbatim: record())
    }

    /// Records what the view was given, and returns its text.
    private func record() -> String {
        probe.theme = theme
        probe.font = font
        return "Probe"
    }
}
