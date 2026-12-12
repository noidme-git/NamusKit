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
