import SwiftUI

extension Theme {
    /// How a theme moves things: springs that settle, with more or less life. Reduce Motion always wins: with it on,
    /// every theme moves as ``reduced`` does.
    ///
    /// The kit's `motion(_:value:)` and `motionTransition(_:)` modifiers, and its controls, move as the theme says.
    /// For an explicit animation of your own, ask the resolved theme's style, which is already ``reduced`` where
    /// Reduce Motion is on:
    ///
    /// ```swift
    /// @Environment(\.resolvedTheme) private var theme
    ///
    /// withAnimation(theme.motion.animation(.standard)) { isExpanded.toggle() }
    /// ```
    public enum MotionStyle: Sendable, Hashable, CaseIterable {
        /// A short ease, without a spring, and views that come and go fade instead of moving: what every style
        /// becomes with Reduce Motion, and a theme's choice for no decorative motion.
        case reduced
        /// Shorter springs that never overshoot.
        case calm
        /// Springs that settle; only an emphasized change overshoots, a little.
        case standard
        /// Livelier springs that overshoot, for media-first and playful apps.
        case expressive

        /// How `motion` moves in this style.
        public func animation(_ motion: Motion) -> Animation {
            switch (self, motion) {
            case (.reduced, _): .easeInOut(duration: 0.15)
            case (.calm, .standard): .spring(duration: 0.3, bounce: 0)
            case (.calm, .quick): .spring(duration: 0.18, bounce: 0)
            case (.calm, .emphasized): .spring(duration: 0.4, bounce: 0)
            case (.standard, .standard): .spring(duration: 0.35, bounce: 0)
            case (.standard, .quick): .spring(duration: 0.2, bounce: 0)
            case (.standard, .emphasized): .spring(duration: 0.5, bounce: 0.15)
            case (.expressive, .standard): .spring(duration: 0.4, bounce: 0.15)
            case (.expressive, .quick): .spring(duration: 0.25, bounce: 0.1)
            case (.expressive, .emphasized): .spring(duration: 0.6, bounce: 0.3)
            }
        }

        /// Whether views that come and go fade rather than move.
        var fadesTransitions: Bool {
            self == .reduced
        }

        /// Whether a pressed control settles a little.
        var settlesPressedControls: Bool {
            self != .reduced
        }

        /// This style with `settings`: reduced while Reduce Motion is on.
        func resolved(for settings: AccessibilityPreferences) -> MotionStyle {
            settings.reducesMotion ? .reduced : self
        }
    }
}
