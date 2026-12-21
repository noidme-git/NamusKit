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

    /// Draws this view's symbol in as the theme moves symbols, once `isDrawn` turns true: stroke by stroke with the
    /// system's draw-on effect, or with a fade while Reduce Motion is on or the theme's motion is reduced. While
    /// `isDrawn` is false the symbol isn't drawn; a symbol drawn from the start shows as it is. Beside
    /// ``motionSymbolSwap()``, the one place the kit decides how a symbol draws itself in; when to draw it, and
    /// whether to draw it only once, stay the view's. VoiceOver reads the symbol by its name either way.
    ///
    /// - Used by: ``OutcomeTemplate``'s check as a success first shows.
    func motionSymbolDraw(isDrawn: Bool) -> some View {
        modifier(MotionSymbolDrawModifier(isDrawn: isDrawn))
    }
}

/// How a symbol draws itself in: pure value code, which the drawn modifier and its tests read alike.
enum MotionSymbolDraw {
    /// How a symbol comes in.
    enum Entrance: Hashable {
        /// Stroke by stroke, with the system's draw-on effect.
        case drawOn
        /// A fade, for motion that's reduced.
        case fade
    }

    /// How a symbol comes in under `motion`: drawn on, unless the motion is reduced, where it fades in.
    static func entrance(in motion: Theme.MotionStyle) -> Entrance {
        motion.fadesTransitions ? .fade : .drawOn
    }
}

private struct MotionSymbolDrawModifier: ViewModifier {
    let isDrawn: Bool

    @Environment(\.resolvedTheme) private var theme

    func body(content: Content) -> some View {
        switch MotionSymbolDraw.entrance(in: theme.motion) {
        case .drawOn:
            // Active, the effect holds the symbol undrawn; let go, it draws the symbol on.
            content.symbolEffect(.drawOn, isActive: !isDrawn)
        case .fade:
            content
                .opacity(isDrawn ? 1 : 0)
                .animation(theme.motion.animation(.standard), value: isDrawn)
        }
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
