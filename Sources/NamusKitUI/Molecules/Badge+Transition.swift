import SwiftUI

/// How a count badge changes when its count does: moving, as the theme moves things, or in place.
///
/// Set it for the badges in a part of an app with `badgeTransition(_:)`:
///
/// ```swift
/// InboxList()
///     .badgeTransition(.none)
/// ```
public struct BadgeTransition: Sendable, Hashable {
    /// Whether the badge moves as its count changes.
    let moves: Bool

    /// The digits roll to the new count, up or down as it moves, and the badge grows for a moment, in the theme's
    /// motion; where motion is reduced, the count changes in place. The default.
    public static let automatic = BadgeTransition(moves: true)

    /// The count changes in place, without moving: for badges that change often, such as many in a list that updates
    /// as people scroll.
    public static let none = BadgeTransition(moves: false)
}

extension View {
    /// Sets how the count badges in this view change when their count does: moving, the default, or in place.
    ///
    /// ```swift
    /// ConversationList()
    ///     .badgeTransition(.none)
    /// ```
    ///
    /// It only sets how badges move, so VoiceOver reads them as it does without it, and it writes nothing to the log.
    /// Reduce Motion, and a theme whose motion is reduced, keep every badge still whatever it says.
    ///
    /// - Made of: the setting the badges under it read.
    /// - Used by: an app's lists and bars whose badges change often.
    public func badgeTransition(_ transition: BadgeTransition) -> some View {
        environment(\.badgeTransition, transition)
    }
}

extension EnvironmentValues {
    /// How the count badges here change when their count does: ``BadgeTransition/automatic`` unless a view above set
    /// another with `badgeTransition(_:)`.
    @Entry var badgeTransition = BadgeTransition.automatic
}
