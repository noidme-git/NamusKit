import SwiftUI
import Testing
@testable import NamusKitUI

/// The theme's focus ring: no kit control showed where keyboard focus was, and its custom styles drew no ring of their
/// own.
@MainActor
struct FocusRingTests {
    @Test(
        "The ring is the focus tone's text colour, at least a point wide, in every theme",
        arguments: Theme.Family.allCases
    )
    func look(family: Theme.Family) {
        let theme = family.theme
        for appearance in Appearance.allCases {
            let palette = theme.palette(for: appearance)
            #expect(FocusRingLook.color(in: palette, borders: theme.borders) == palette[theme.borders.focusTone].text)
        }
        #expect(FocusRingLook.width(theme.borders) >= .thin)
    }

    @Test("A focused control draws the ring in its shape; an unfocused one draws nothing")
    func draws() throws {
        func pixels(isFocused: Bool) throws -> Pixels {
            let view = Color.clear
                .frame(width: 60, height: 30)
                .focusRing(isFocused: isFocused, in: Capsule())
                .padding(4)
                .theme(.solid)
                .environment(\.colorScheme, .light)
            let image = try #require(OffscreenDrawing.image(of: view, scale: 2))
            return try #require(Pixels(image))
        }
        let palette = Theme.solid.palette(for: .light)
        let ring = FocusRingLook.color(in: palette, borders: Theme.solid.borders)
        let focused = try pixels(isFocused: true)
        #expect(focused.count(of: ring, inColumns: 0..<focused.width) > 0)
        let unfocused = try pixels(isFocused: false)
        #expect(!unfocused.hasVisiblePixels)
    }

    /// The system's effect was turned off whatever the focus, so a control whose style was never told it was focused
    /// showed no focus at all.
    @Test("The system's focus effect gives way only while the theme's ring draws")
    func systemEffect() {
        #expect(FocusRingLook.replacesSystemEffect(isFocused: true))
        #expect(!FocusRingLook.replacesSystemEffect(isFocused: false))
    }

    /// Forced keyboard focus drew the ring only on controls the arrow keys step, so a preview or a test of a button
    /// showed no ring.
    @Test("The ring shows with the system's focus, or with keyboard focus forced on an enabled control")
    func shown() {
        #expect(FocusRingLook.isShown(isFocused: true, forced: [], isEnabled: true))
        #expect(!FocusRingLook.isShown(isFocused: false, forced: [], isEnabled: true))
        #expect(FocusRingLook.isShown(isFocused: false, forced: .keyboardFocus, isEnabled: true))
        #expect(!FocusRingLook.isShown(isFocused: false, forced: .keyboardFocus, isEnabled: false))
        #expect(!FocusRingLook.isShown(isFocused: false, forced: .reducesMotion, isEnabled: true))
    }

    /// The chip toggle's ring was in the small controls' corners, whatever the chip's own shape.
    @Test(
        "A chip toggle's ring follows the chip's shape, from the theme or its tokens",
        arguments: [nil, Theme.ControlShape.capsule, .roundedRectangle]
    )
    func chipRing(shape: Theme.ControlShape?) {
        for family in Theme.Family.allCases {
            var theme = family.theme
            theme.components = Theme.Components(chip: ChipTokens(shape: shape))
            let resolved = ResolvedTheme(theme: theme, settings: .standard)
            let chip = ChipMetrics(resolved.components.chip, in: resolved)
            #expect(ChipToggle.focusShape(in: resolved) == chip.shape)
        }
    }
}
