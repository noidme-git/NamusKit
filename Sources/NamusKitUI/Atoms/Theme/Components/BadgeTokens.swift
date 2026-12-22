import SwiftUI

/// Values that change how badges look and move: the side a badge is at least, and how much a count badge grows as its
/// count changes. ``Badge`` draws with them, and a rating's pill (``RatingIndicator``), drawn as a badge, takes their
/// least side too.
///
/// Every value is optional: nil keeps the kit's own. The least side is a length like the theme's own: in points at the
/// regular density, scaled by the theme's ``Theme/Density`` onto the 2-point grid, never below 2 points, and grown with
/// the caption's text, up to twice.
///
/// ```swift
/// CartButton()
///     .componentTokens(\.badge, BadgeTokens(minimumSide: 20, changeScale: 1.25))
/// ```
///
/// However large the scale, a badge grows only inside a change of its count that the app animates, and only while the
/// theme moves things: where Reduce Motion is on, or the theme's motion is reduced, or the app turned its movement off
/// with `badgeTransition(_:)`, its count changes in place. A scale below 1 never shrinks it.
public struct BadgeTokens: Sendable, Hashable {
    /// The side a badge is at least, both tall and wide, in points at the regular density and the default text size,
    /// so a one-digit count sits in a circle where the theme's controls are capsules. Longer words widen the badge past
    /// it. Nil: 18.
    public var minimumSide: CGFloat?

    /// How large a count badge grows for a moment as its count changes, as a scale of its size: 1.2 grows it by a
    /// fifth, and 1 doesn't grow it. Nil: 1.15.
    public var changeScale: CGFloat?

    /// Creates badge tokens; each value left out keeps the kit's.
    ///
    /// - Parameters:
    ///   - minimumSide: The side a badge is at least, in points at the regular density and the default text size.
    ///   - changeScale: How large a count badge grows for a moment as its count changes, as a scale of its size.
    public init(minimumSide: CGFloat? = nil, changeScale: CGFloat? = nil) {
        self.minimumSide = minimumSide
        self.changeScale = changeScale
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: BadgeTokens) -> BadgeTokens {
        BadgeTokens(
            minimumSide: overrides.minimumSide ?? minimumSide,
            changeScale: overrides.changeScale ?? changeScale
        )
    }
}
