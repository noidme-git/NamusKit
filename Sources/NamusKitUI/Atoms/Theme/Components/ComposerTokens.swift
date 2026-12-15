import SwiftUI

/// Values that change how a composer looks: the padding around it, the space between its parts, and how many lines
/// its field grows to before it scrolls. ``Composer`` draws with them; its buttons and the app's accessory follow
/// their own tokens.
///
/// Every value is optional: nil keeps the theme's own, worked out where the composer is drawn. Lengths are in points
/// at the regular density, before the theme's density scales them.
///
/// ```swift
/// ConversationScreen()
///     .componentTokens(\.composer, ComposerTokens(maximumLines: 4))
/// ```
public struct ComposerTokens: Sendable, Hashable {
    /// The padding around the composer's parts. Nil: the theme's small space.
    public var padding: CGFloat?
    /// The space between the composer's parts. Nil: the theme's extra-small space.
    public var spacing: CGFloat?
    /// How many lines the field grows to before what's typed scrolls inside it, at least 1. Nil: 6.
    public var maximumLines: Int?

    /// Creates composer tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - padding: The padding around the composer's parts.
    ///   - spacing: The space between the composer's parts.
    ///   - maximumLines: How many lines the field grows to before what's typed scrolls inside it.
    public init(padding: CGFloat? = nil, spacing: CGFloat? = nil, maximumLines: Int? = nil) {
        self.padding = padding
        self.spacing = spacing
        self.maximumLines = maximumLines
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: ComposerTokens) -> ComposerTokens {
        ComposerTokens(
            padding: overrides.padding ?? padding,
            spacing: overrides.spacing ?? spacing,
            maximumLines: overrides.maximumLines ?? maximumLines
        )
    }
}
