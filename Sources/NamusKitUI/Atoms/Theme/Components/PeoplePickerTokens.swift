import SwiftUI

/// Values that change how a list of people to choose from lays out: the space between its title, the people chosen,
/// its search and its rows, and beside each row's mark, and the space around each row's content. ``PeoplePicker``
/// draws with them; its rows' card takes the theme's card surface, its faces their look from the theme's person
/// colours, and its search field its look from ``SearchFieldTokens``.
///
/// Every value is optional: nil keeps the theme's own, worked out where the list is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them.
///
/// ```swift
/// ForwardSheet()
///     .componentTokens(\.peoplePicker, PeoplePickerTokens(padding: 12))
/// ```
public struct PeoplePickerTokens: Sendable, Hashable {
    /// The space between the title, the people chosen, the search and the rows, between the faces of those chosen,
    /// and between each row's mark and its content. Nil: the theme's small space.
    public var spacing: CGFloat?
    /// The space around each row's content, inside the card. Nil: the theme's medium space.
    public var padding: CGFloat?

    /// Creates people picker tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - spacing: The space between the list's parts, and beside each row's mark.
    ///   - padding: The space around each row's content.
    public init(spacing: CGFloat? = nil, padding: CGFloat? = nil) {
        self.spacing = spacing
        self.padding = padding
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: PeoplePickerTokens) -> PeoplePickerTokens {
        PeoplePickerTokens(
            spacing: overrides.spacing ?? spacing,
            padding: overrides.padding ?? padding
        )
    }
}
