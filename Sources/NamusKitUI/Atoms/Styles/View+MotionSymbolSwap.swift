import SwiftUI

extension View {
    /// Swaps this view's symbol for the next as the theme moves symbols: with the system's replace effect, or with a
    /// fade while Reduce Motion is on or the theme's motion is reduced, so a symbol that changes, such as a mark that
    /// fills or a copy button's checkmark, doesn't move for people who turned motion down. The one place the kit
    /// decides it, beside ``SwiftUI/View/motion(_:value:)`` and ``SwiftUI/View/motionTransition(_:)``; the change,
    /// and any animation that times it, stay the view's.
    func motionSymbolSwap() -> some View {
        modifier(MotionSymbolSwapModifier())
    }

    /// Changes this view's number to the next as the theme moves numbers: its digits roll to `value` with the system's
    /// numeric transition, up or down as the number moves, or change in place while Reduce Motion is on, the theme's
    /// motion is reduced, or the view says it doesn't move (`rolls` false). Beside ``motionSymbolSwap()``, the one
    /// place the kit decides how a number changes; the change, and the animation that times it, stay the view's.
    func motionNumberChange(_ value: Double, rolls: Bool = true) -> some View {
        modifier(MotionNumberChangeModifier(value: value, rolls: rolls))
    }
}

private struct MotionSymbolSwapModifier: ViewModifier {
    @Environment(\.resolvedTheme) private var theme

    func body(content: Content) -> some View {
        content.contentTransition(theme.motion.fadesTransitions ? .opacity : .symbolEffect(.replace))
    }
}

/// How a number that changes moves: pure value code, which the drawn modifier and its tests read alike.
enum MotionNumberChange {
    /// The content transition of a number changing to `value` in `motion`: the system's numeric transition, which rolls
    /// the digits by the way the number moves, unless the motion is reduced or the number doesn't roll (`rolls` false),
    /// where it changes in place.
    static func transition(for value: Double, motion: Theme.MotionStyle, rolls: Bool) -> ContentTransition {
        rolls && !motion.fadesTransitions ? .numericText(value: value) : .identity
    }
}

private struct MotionNumberChangeModifier: ViewModifier {
    let value: Double
    let rolls: Bool

    @Environment(\.resolvedTheme) private var theme

    func body(content: Content) -> some View {
        content.contentTransition(MotionNumberChange.transition(for: value, motion: theme.motion, rolls: rolls))
    }
}
