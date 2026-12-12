import SwiftUI

/// Values that change how place rows look: the shape their icon is filled in and its tone, and the space between the
/// icon and the words. ``PlaceRow`` draws with them.
///
/// Every value is optional: nil keeps the theme's own. The space is in points at the regular density, before the
/// theme's density scales it.
///
/// ```swift
/// PickupPointsList()
///     .componentTokens(\.placeRow, PlaceRowTokens(iconShape: .roundedSquare))
/// ```
///
/// The colour is a tone, never a colour, so the theme's checks cover it (``Theme/verify(overrides:)``). A chosen place
/// shows a checkmark, and the person's own location its own symbol, so neither shows by colour alone. Whatever the
/// values, the row takes taps over at least ``HitArea/minimumSize``.
public struct PlaceRowTokens: Sendable, Hashable {
    /// The shape the icon is filled in. Nil: a circle.
    public var iconShape: IconTile.FillShape?
    /// The tone the icon is filled in. Nil: the accent.
    public var iconTone: Tone?
    /// The space between the icon, the words and the checkmark. Nil: the theme's medium space.
    public var spacing: CGFloat?

    /// Creates place row tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - iconShape: The shape the icon is filled in.
    ///   - iconTone: The tone the icon is filled in.
    ///   - spacing: The space between the icon, the words and the checkmark.
    public init(iconShape: IconTile.FillShape? = nil, iconTone: Tone? = nil, spacing: CGFloat? = nil) {
        self.iconShape = iconShape
        self.iconTone = iconTone
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: PlaceRowTokens) -> PlaceRowTokens {
        PlaceRowTokens(
            iconShape: overrides.iconShape ?? iconShape,
            iconTone: overrides.iconTone ?? iconTone,
            spacing: overrides.spacing ?? spacing
        )
    }

    /// The shape the icon is filled in.
    var resolvedIconShape: IconTile.FillShape {
        iconShape ?? .circle
    }

    /// The tone the icon is filled in.
    var resolvedIconTone: Tone {
        iconTone ?? .accent
    }

    /// The space between the row's parts in `theme`.
    func spacing(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.spacing(spacing, in: theme, standard: theme.spacing.medium)
    }
}
