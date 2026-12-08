import SwiftUI

/// How things move: springs that settle without bouncing, and a short fade instead when Reduce Motion is on.
///
/// ```swift
/// Panel(isExpanded: isExpanded)
///     .motion(.standard, value: isExpanded)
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

    /// The motion's spring, or a short fade when `reduceMotion` is `true`.
    public func animation(reduceMotion: Bool) -> Animation {
        reduceMotion ? Self.reduced : animation
    }

    /// What every motion becomes with Reduce Motion on: a short ease that doesn't travel far.
    public static let reduced: Animation = .easeInOut(duration: 0.15)
}

extension View {
    /// Animates changes to `value` with `motion`, or with a short fade when Reduce Motion is on.
    public func motion<Value: Equatable>(_ motion: Motion, value: Value) -> some View {
        modifier(MotionModifier(motion: motion, value: value))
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
