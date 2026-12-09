import SwiftUI

/// What kind of change is moving. The theme's ``Theme/MotionStyle`` decides how each kind moves, and Reduce Motion
/// turns every kind into a short ease.
///
/// An ease changes how a change is timed, not how far it goes, so a view that slides would still slide. Views that
/// come and go therefore take the `motionTransition(_:)` modifier, which fades them in and out instead of moving them
/// while Reduce Motion is on, as Apple's guidelines ask, or while the theme's motion is ``Theme/MotionStyle/reduced``.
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
    /// A change that should be noticed: something arriving, a confirmation.
    case emphasized
}

extension View {
    /// Animates changes to `value` with `motion`, as the theme moves it, or with a short ease while Reduce Motion is
    /// on.
    ///
    /// Each ``Motion`` is timed by the theme's ``Theme/MotionStyle``: ``Motion/quick`` for small changes such as a
    /// selection, ``Motion/standard`` for most, ``Motion/emphasized`` for one that should be noticed.
    ///
    /// ```swift
    /// Panel(isExpanded: isExpanded)
    ///     .motion(.standard, value: isExpanded)
    /// ```
    ///
    /// It only times how the view changes, so VoiceOver reads the view as it is, and it writes nothing to the log: the
    /// change it animates is the app's to write. Don't use it to make a view come or go: an ease doesn't stop a slide
    /// for people who turned motion down, so give the view ``SwiftUI/View/motionTransition(_:)``.
    ///
    /// - Made of: the theme's animation for the motion, reduced when motion is reduced.
    /// - Used by: `concealed(_:label:)`, and an app's own changes.
    public func motion<Value: Equatable>(_ motion: Motion, value: Value) -> some View {
        modifier(MotionModifier(motion: motion, value: value))
    }

    /// Inserts and removes this view with `transition`, or with a fade while Reduce Motion is on or the theme's
    /// motion is reduced, so it doesn't slide, push or zoom for people who turned motion down.
    ///
    /// ```swift
    /// if isShowingDetails {
    ///     Details()
    ///         .motionTransition(.move(edge: .trailing))
    /// }
    /// ```
    ///
    /// It only moves the view in and out, so VoiceOver reads the view as it is, and it writes nothing to the log: the
    /// change that shows or hides the view is the app's to write. Don't use it for a change to a view that stays: that
    /// takes ``SwiftUI/View/motion(_:value:)``.
    ///
    /// - Made of: the transition given, or an opacity fade where motion is reduced.
    /// - Used by: `concealed(_:label:)`, and an app's views that come and go.
    public func motionTransition(_ transition: some Transition) -> some View {
        modifier(MotionTransitionModifier(transition: AnyTransition(transition)))
    }
}

private struct MotionModifier<Value: Equatable>: ViewModifier {
    let motion: Motion
    let value: Value

    @Environment(\.resolvedTheme) private var theme

    func body(content: Content) -> some View {
        content.animation(theme.motion.animation(motion), value: value)
    }
}

private struct MotionTransitionModifier: ViewModifier {
    let transition: AnyTransition

    @Environment(\.resolvedTheme) private var theme

    func body(content: Content) -> some View {
        content.transition(theme.motion.fadesTransitions ? .opacity : transition)
    }
}
