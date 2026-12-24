import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The solid and floating button styles, beyond the colours and sizes their chrome shares with every kit button.
struct ButtonStylesTests {
    /// Liquid Glass answers a press itself; any other floating surface settles as a solid button does.
    @Test("A floating button settles unless its surface is drawn as Liquid Glass", arguments: Theme.Family.allCases)
    func floatingSettles(family: Theme.Family) {
        let standard = ResolvedTheme(theme: family.theme, settings: .standard)
        let reduced = ResolvedTheme(theme: family.theme, settings: AccessibilityPreferences(reducesTransparency: true))
        for backdrop in FloatingButtonStyle.Backdrop.allCases {
            let isGlass = if case .glass = family.theme.surfaces[backdrop.role] { true } else { false }
            #expect(standard.drawsGlass(for: backdrop.role) == isGlass, "\(family): \(backdrop)")
            #expect(reduced.drawsGlass(for: backdrop.role) == false, "\(family): \(backdrop)")
        }
    }
}

@MainActor
struct ButtonStylesAccessibilityTests {
    /// The tap area was a value the tests built, so a chrome that stopped applying it failed nothing.
    @Test("The solid, floating, icon and mark buttons, as drawn, each give their label the kit button's tap area")
    func styledButtons() {
        func label() -> Text {
            Text(verbatim: "Continue")
        }
        let drawn = [
            AppliedAccessibilityReading.values(in: Button {} label: { label() }.buttonStyle(.primary)),
            AppliedAccessibilityReading.values(in: Button {} label: { label() }.buttonStyle(.secondary)),
            AppliedAccessibilityReading.values(in: Button {} label: { label() }.buttonStyle(.floating)),
            AppliedAccessibilityReading.values(in: IconButton("Share", systemImage: "square.and.arrow.up") {}),
            AppliedAccessibilityReading.values(
                in: IconButton("Share", systemImage: "square.and.arrow.up", style: .floating) {}
            ),
            AppliedAccessibilityReading.values(in: Button {} label: { label() }.buttonStyle(MarkButtonStyle()))
        ]
        for (index, values) in drawn.enumerated() {
            #expect(values.contains(ButtonChromeLook.labelAccessibility), "button \(index)")
        }
    }
}
