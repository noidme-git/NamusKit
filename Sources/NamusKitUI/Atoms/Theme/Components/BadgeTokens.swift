import SwiftUI

/// Values that change how badges move. ``Badge`` draws with them.
///
/// Every value is optional: nil keeps the kit's own.
///
/// ```swift
/// CartButton()
///     .componentTokens(\.badge, BadgeTokens(changeScale: 1.25))
/// ```
///
/// However large the scale, a badge grows only inside a change of its count that the app animates, and only while the
/// theme moves things: where Reduce Motion is on, or the theme's motion is reduced, or the app turned its movement off
/// with `badgeTransition(_:)`, its count changes in place. A scale below 1 never shrinks it.
public struct BadgeTokens: Sendable, Hashable {
    /// How large a count badge grows for a moment as its count changes, as a scale of its size: 1.2 grows it by a
    /// fifth, and 1 doesn't grow it. Nil: 1.15.
    public var changeScale: CGFloat?

    /// Creates badge tokens; each value left out keeps the kit's.
    ///
    /// - Parameters:
    ///   - changeScale: How large a count badge grows for a moment as its count changes, as a scale of its size.
    public init(changeScale: CGFloat? = nil) {
        self.changeScale = changeScale
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: BadgeTokens) -> BadgeTokens {
        BadgeTokens(changeScale: overrides.changeScale ?? changeScale)
    }
}
