import SwiftUI

/// Values that change how a list people search lays out: the space between its title, its search and its rows, and
/// beside each row's mark, and the space around each row's content. ``OptionSearchList`` draws with them; its rows'
/// card takes the theme's card surface, and its search field its look from ``SearchFieldTokens``.
///
/// Every value is optional: nil keeps the theme's own, worked out where the list is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them.
///
/// ```swift
/// LanguagePreference()
///     .componentTokens(\.optionSearchList, OptionSearchListTokens(padding: 12))
/// ```
public struct OptionSearchListTokens: Sendable, Hashable {
    /// The space between the title, the search and the rows, and between each row's mark and its content. Nil: the
    /// theme's small space.
    public var spacing: CGFloat?
    /// The space around each row's content, inside the card. Nil: the theme's medium space.
    public var padding: CGFloat?

    /// Creates option search list tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - spacing: The space between the title, the search and the rows, and beside each row's mark.
    ///   - padding: The space around each row's content.
    public init(spacing: CGFloat? = nil, padding: CGFloat? = nil) {
        self.spacing = spacing
        self.padding = padding
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: OptionSearchListTokens) -> OptionSearchListTokens {
        OptionSearchListTokens(
            spacing: overrides.spacing ?? spacing,
            padding: overrides.padding ?? padding
        )
    }
}
