import SwiftUI

/// How things move: springs that settle, of which only ``emphasized`` overshoots a little.
///
/// With Reduce Motion on, every motion becomes ``reduced``: a short ease, without a spring. An ease changes how a
/// change is timed, not how far it goes, so a view that slides would still slide. Views that come and go therefore
/// take the `motionTransition(_:)` modifier, which fades them in and out instead of moving them while Reduce Motion is
/// on, as Apple's guidelines ask.
///
/// ```swift
/// Panel(isExpanded: isExpanded)
///     .motion(.standard, value: isExpanded)
///
/// if showsToolbar {
///     Toolbar()
///         .motionTransition(.move(edge: .bottom))
/// }
/// ```
public enum Motion: Sendable, Hashable, CaseIterable {
    /// Most changes: a row appearing, a panel opening, a bar sliding in.
    case standard
    /// Small, quick changes: a button's pressed state, a chip's selection.
    case quick
    /// A change that should be noticed: something arriving, a confirmation. It overshoots a little.
    case emphasized

    /// The motion's spring.
    public var animation: Animation {
        switch self {
        case .standard: .spring(duration: 0.35, bounce: 0)
        case .quick: .spring(duration: 0.2, bounce: 0)
        case .emphasized: .spring(duration: 0.5, bounce: 0.15)
        }
    }

    /// The motion's spring, or ``reduced`` when `reduceMotion` is `true`.
    public func animation(reduceMotion: Bool) -> Animation {
        reduceMotion ? Self.reduced : animation
    }

    /// What every motion becomes with Reduce Motion on: a 0.15-second ease, without a spring or an overshoot. It
    /// shortens a change but doesn't shrink it; to fade views that come and go rather than move them, use the
    /// `motionTransition(_:)` modifier.
    public static let reduced: Animation = .easeInOut(duration: 0.15)
}

extension View {
    /// Animates changes to `value` with `motion`, or with ``Motion/reduced`` when Reduce Motion is on.
    public func motion<Value: Equatable>(_ motion: Motion, value: Value) -> some View {
        modifier(MotionModifier(motion: motion, value: value))
    }

    /// Inserts and removes this view with `transition`, or with a fade when Reduce Motion is on, so it doesn't slide,
    /// push or zoom for people who turned motion down.
    ///
    /// ```swift
    /// if isShowingDetails {
    ///     Details()
    ///         .motionTransition(.move(edge: .trailing))
    /// }
    /// ```
    public func motionTransition(_ transition: some Transition) -> some View {
        modifier(MotionTransitionModifier(transition: AnyTransition(transition)))
    }
}

/// How a view comes and goes: as asked, or by fading while Reduce Motion is on.
enum MotionTransitionKind: Hashable {
    /// The transition the view asked for.
    case requested
    /// A fade, in place of any movement.
    case fade

    init(reduceMotion: Bool) {
        self = reduceMotion ? .fade : .requested
    }
}

private struct MotionModifier<Value: Equatable>: ViewModifier {
    let motion: Motion
    let value: Value

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(motion.animation(reduceMotion: reduceMotion), value: value)
    }
}

private struct MotionTransitionModifier: ViewModifier {
    let transition: AnyTransition

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.transition(MotionTransitionKind(reduceMotion: reduceMotion) == .fade ? .opacity : transition)
    }
}
