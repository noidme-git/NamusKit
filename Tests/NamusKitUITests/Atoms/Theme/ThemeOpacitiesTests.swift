import SwiftUI
import Testing
@testable import NamusKitUI

/// The theme's state opacities: the one owner of how far a pressed control dims and settles, how far disabled
/// content fades and how faint a pulse gets.
struct ThemeOpacitiesTests {
    @Test("The standard values are the kit's: pressed at 0.75 and 97%, disabled at half, a pulse down to 0.45")
    func standard() {
        let standard = Theme.Opacities.standard
        #expect(standard.pressed == 0.75)
        #expect(standard.pressedScale == 0.97)
        #expect(standard.disabled == 0.5)
        #expect(standard.pulseFloor == 0.45)
        #expect(Theme.Opacities() == standard)
    }

    @Test("Every built-in family uses the standard values", arguments: Theme.Family.allCases)
    func families(family: Theme.Family) {
        #expect(family.theme.opacities == .standard)
    }

    @Test("A value outside 0 to 1, or not a number, is kept within it", arguments: [
        (-0.2, 0.0), (1.4, 1.0), (0.3, 0.3), (Double.nan, 1.0)
    ])
    func clamped(given: Double, kept: Double) {
        let made = Theme.Opacities(pressed: given, pressedScale: CGFloat(given), disabled: given, pulseFloor: given)
        #expect(made.pressed == kept && made.disabled == kept && made.pulseFloor == kept)
        #expect(made.pressedScale == CGFloat(kept))
        var changed = Theme.Opacities.standard
        changed.pressed = given
        changed.pressedScale = CGFloat(given)
        changed.disabled = given
        changed.pulseFloor = given
        #expect(changed == made)
    }

    @Test("A theme's opacities are part of it, and reach what the kit draws through the resolved theme")
    func reachTheViews() throws {
        let opacities = Theme.Opacities(pressed: 0.6, pressedScale: 0.9, disabled: 0.3, pulseFloor: 0.2)
        let theme = Theme(opacities: opacities)
        #expect(theme != .glass)
        let resolved = ResolvedTheme(theme: theme, settings: .standard)
        #expect(resolved.opacities == opacities)
        #expect(resolved.pressedScale(isPressed: true) == 0.9)
        #expect(try #require(resolved.pulse).minimumOpacity == 0.2)
        let disabled = SurfaceRequest(role: .floatingControl, content: .disabled)
        #expect(SurfaceLook(disabled, in: theme, appearance: .dark).foreground == .own(opacity: 0.3))
    }

    @Test("Reduce Motion keeps the press's dimming but not its settling, and stops the pulse")
    func reduceMotion() {
        let reduced = ResolvedTheme(theme: .glass, settings: AccessibilityPreferences(reducesMotion: true))
        #expect(reduced.opacities.pressed == Theme.Opacities.standard.pressed)
        #expect(reduced.pressedScale(isPressed: true) == 1)
        #expect(reduced.pulse == nil)
    }

    @Test("A focused surface is edged in the theme's focus tone, the accent by default")
    func focusTone() throws {
        let request = SurfaceRequest(role: .field, isFocused: true)
        let palette = Theme.glass.palette(for: .light)
        let standard = try #require(SurfaceLook(request, in: .glass, appearance: .light).edge)
        #expect(standard.color == palette.accent.text)
        var borders = Theme.Borders.standard
        borders.focusTone = .success
        let edge = try #require(SurfaceLook(request, in: Theme(borders: borders), appearance: .light).edge)
        #expect(edge.color == palette.success.text)
    }
}
