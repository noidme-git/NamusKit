import SwiftUI

/// Accessibility settings forced on for the views below, whatever the system's are: how the kit's previews and gallery
/// samples show what a setting changes, where SwiftUI gives no public way to set it.
///
/// The theme reads each one as it reads the system's own setting (``AccessibilityPreferences``), so a view drawn with
/// one forced on looks exactly as it does with the setting on.
///
/// ```swift
/// SegmentedRing(seen: [true, false])
///     .forcingAccessibility(.differentiatesWithoutColor)
/// ```
package struct ForcedAccessibility: OptionSet, Hashable, Sendable {
    package let rawValue: Int

    /// The settings `rawValue`'s bits stand for.
    package init(rawValue: Int) {
        self.rawValue = rawValue
    }

    /// Reduce Transparency.
    package static let reducesTransparency = ForcedAccessibility(rawValue: 1 << 0)
    /// Reduce Motion.
    package static let reducesMotion = ForcedAccessibility(rawValue: 1 << 1)
    /// Differentiate Without Color.
    package static let differentiatesWithoutColor = ForcedAccessibility(rawValue: 1 << 2)
    /// A hardware keyboard's or Full Keyboard Access's focus on every enabled kit control below, so the theme's focus
    /// ring (`focusRing(isFocused:in:)`) shows on each as it does with the system's focus.
    package static let keyboardFocus = ForcedAccessibility(rawValue: 1 << 3)
    /// Increase Contrast: the theme's colours and borders at increased contrast, as ``Appearance`` and
    /// ``AccessibilityPreferences`` read the system's setting.
    package static let increasesContrast = ForcedAccessibility(rawValue: 1 << 4)
    /// Button Shapes (Show Borders): the theme's edge on everything people act on, and a mark on the controls drawn
    /// without a shape, as ``AccessibilityPreferences`` reads the system's setting.
    package static let showsButtonShapes = ForcedAccessibility(rawValue: 1 << 5)
}

extension EnvironmentValues {
    /// The accessibility settings forced on for the views below: none unless a preview or a sample forces some.
    @Entry var forcedAccessibility: ForcedAccessibility = []
}

extension View {
    /// Forces `settings` on for the views below, besides any forced further up, as the kit's previews and samples
    /// show what a setting changes.
    package func forcingAccessibility(_ settings: ForcedAccessibility) -> some View {
        transformEnvironment(\.forcedAccessibility) { forced in
            forced.formUnion(settings)
        }
    }
}
