import Foundation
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
            switch self {
            case .reduced: .easeInOut(duration: duration(motion))
            case .calm, .standard, .expressive: .spring(duration: duration(motion), bounce: bounce(motion))
            }
        }

        /// How long `motion` takes in this style, in seconds: the duration of its ``animation(_:)``, for a view that
        /// moves in steps of its own, such as a shake, at the theme's pace.
        func duration(_ motion: Motion) -> TimeInterval {
            switch (self, motion) {
            case (.reduced, _): 0.15
            case (.calm, .quick): 0.18
            case (.calm, .standard): 0.3
            case (.calm, .emphasized): 0.4
            case (.standard, .quick): 0.2
            case (.standard, .standard): 0.35
            case (.standard, .emphasized): 0.5
            case (.expressive, .quick): 0.25
            case (.expressive, .standard): 0.4
            case (.expressive, .emphasized): 0.6
            }
        }

        /// How far `motion` overshoots in this style, as a spring's bounce: none where it's calm, or reduced, which
        /// doesn't spring.
        private func bounce(_ motion: Motion) -> Double {
            switch (self, motion) {
            case (.reduced, _), (.calm, _), (.standard, .quick), (.standard, .standard): 0
            case (.standard, .emphasized), (.expressive, .standard): 0.15
            case (.expressive, .quick): 0.1
            case (.expressive, .emphasized): 0.3
            }
        }

        /// How long one pulse of something that waits takes in this style, in seconds, such as a placeholder while
        /// its content loads: slower where motion is calm, quicker where it's lively; nil where motion is reduced,
        /// which doesn't pulse. How faint a pulse gets is the theme's ``Theme/Opacities/pulseFloor``.
        var pulsePeriod: TimeInterval? {
            switch self {
            case .reduced: nil
            case .calm: 2
            case .standard: 1.6
            case .expressive: 1.2
            }
        }

        /// How often a view the clock moves is drawn again while it moves, such as a pulsing placeholder, a turning
        /// progress ring or a hold's progress: often enough for motion this steady to look smooth, and no more, so a
        /// screen of them doesn't redraw at the display's full rate, 120 times a second on some displays.
        static let frameInterval: TimeInterval = 1.0 / 30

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

extension Theme.MotionStyle {
    /// A pulse: an opacity that falls and rises smoothly, again and again, on a clock every view shares, so all that
    /// pulse do it together.
    struct Pulse: Hashable, Sendable {
        /// The time of one pulse, in seconds.
        let period: TimeInterval
        /// The lowest opacity in a pulse, halfway through it.
        let minimumOpacity: Double

        /// The opacity at `date`: fully opaque at the start of each pulse, at ``minimumOpacity`` halfway through, and
        /// smooth between. A period of zero or less doesn't pulse.
        func opacity(at date: Date) -> Double {
            guard period > 0 else { return 1 }
            let phase = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period
            let depth = (1 - cos(2 * .pi * phase)) / 2
            return 1 - (1 - minimumOpacity) * depth
        }
    }
}
