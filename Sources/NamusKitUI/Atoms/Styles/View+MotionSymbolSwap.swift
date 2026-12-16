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
}

private struct MotionSymbolSwapModifier: ViewModifier {
    @Environment(\.resolvedTheme) private var theme

    func body(content: Content) -> some View {
        content.contentTransition(theme.motion.fadesTransitions ? .opacity : .symbolEffect(.replace))
    }
}
