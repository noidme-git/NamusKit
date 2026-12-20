import SwiftUI

/// Values that change how action tiles look: the width of their symbol's shape, the tone a tile that's on is filled
/// in, and the space between the symbol and its word. ``ActionTile`` draws with them.
///
/// Every value is optional: nil keeps the theme's own. Lengths are in points at the regular density and the default
/// text size: the theme's density scales them, and the symbol's shape still grows with Dynamic Type, up to twice its
/// size.
///
/// ```swift
/// CallControls(controls) { control in model.press(control) }
///     .componentTokens(\.actionTile, ActionTileTokens(diameter: 64, onTone: .success))
/// ```
///
/// The colour is a tone, never a colour, so the theme's checks cover it (``Theme/verify(overrides:)``). Whatever the
/// values, a tile takes taps over at least ``HitArea/minimumSize`` and shows the theme's focus ring.
public struct ActionTileTokens: Sendable, Hashable {
    /// The width and height of the symbol's shape. Nil: 52 points, a call control's.
    public var diameter: CGFloat?
    /// The tone a tile that's on is filled in. Nil: the accent.
    public var onTone: Tone?
    /// The space between the symbol and its word. Nil: the theme's extra-small space.
    public var spacing: CGFloat?

    /// Creates action tile tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - diameter: The width and height of the symbol's shape.
    ///   - onTone: The tone a tile that's on is filled in.
    ///   - spacing: The space between the symbol and its word.
    public init(diameter: CGFloat? = nil, onTone: Tone? = nil, spacing: CGFloat? = nil) {
        self.diameter = diameter
        self.onTone = onTone
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: ActionTileTokens) -> ActionTileTokens {
        ActionTileTokens(
            diameter: overrides.diameter ?? diameter,
            onTone: overrides.onTone ?? onTone,
            spacing: overrides.spacing ?? spacing
        )
    }

    /// The standard width of the symbol's shape, in points at the regular density and the default text size.
    static let standardDiameter: CGFloat = 52

    /// The width of the symbol's shape in `theme`, at the regular text size: on the 2-point grid, at least 2 points.
    func diameter(in theme: ResolvedTheme) -> CGFloat {
        Spacing.onGrid(TokenSafety.length(diameter ?? Self.standardDiameter) * theme.density.scale)
    }

    /// The tone a tile that's on is filled in.
    var resolvedOnTone: Tone {
        onTone ?? .accent
    }

    /// The space between the symbol and its word in `theme`.
    func spacing(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.densityLength(spacing, otherwise: theme.spacing.xSmall, in: theme)
    }
}
