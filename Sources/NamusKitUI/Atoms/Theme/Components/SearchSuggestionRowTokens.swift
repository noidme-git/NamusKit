import SwiftUI

/// Values that change how search suggestion rows look: the symbol of each kind of suggestion, the symbol of the button
/// that fills the search field, and the space between a row's parts. ``SearchSuggestionRow`` draws with them.
///
/// Every value is optional: nil keeps the theme's own, worked out where the row is drawn. Lengths are in points at the
/// regular density, before the theme's density scales them.
///
/// ```swift
/// Suggestions()
///     .componentTokens(\.searchSuggestionRow, SearchSuggestionRowTokens(recentSymbol: "clock"))
/// ```
public struct SearchSuggestionRowTokens: Sendable, Hashable {
    /// The SF Symbol before a recent search. Nil: a clock turning back, "clock.arrow.circlepath".
    public var recentSymbol: String?
    /// The SF Symbol before a suggestion. Nil: a magnifying glass, "magnifyingglass".
    public var suggestionSymbol: String?
    /// The SF Symbol before a category. Nil: a grid, "square.grid.2x2".
    public var categorySymbol: String?
    /// The SF Symbol of the button that puts a suggestion in the search field. Nil: an arrow up and to the leading
    /// side, "arrow.up.backward".
    public var fillSymbol: String?
    /// The space between a row's symbol, words and button. Nil: the theme's medium space.
    public var spacing: CGFloat?

    /// Creates search suggestion row tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - recentSymbol: The SF Symbol before a recent search.
    ///   - suggestionSymbol: The SF Symbol before a suggestion.
    ///   - categorySymbol: The SF Symbol before a category.
    ///   - fillSymbol: The SF Symbol of the button that puts a suggestion in the search field.
    ///   - spacing: The space between a row's symbol, words and button.
    public init(
        recentSymbol: String? = nil,
        suggestionSymbol: String? = nil,
        categorySymbol: String? = nil,
        fillSymbol: String? = nil,
        spacing: CGFloat? = nil
    ) {
        self.recentSymbol = recentSymbol
        self.suggestionSymbol = suggestionSymbol
        self.categorySymbol = categorySymbol
        self.fillSymbol = fillSymbol
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: SearchSuggestionRowTokens) -> SearchSuggestionRowTokens {
        SearchSuggestionRowTokens(
            recentSymbol: overrides.recentSymbol ?? recentSymbol,
            suggestionSymbol: overrides.suggestionSymbol ?? suggestionSymbol,
            categorySymbol: overrides.categorySymbol ?? categorySymbol,
            fillSymbol: overrides.fillSymbol ?? fillSymbol,
            spacing: overrides.spacing ?? spacing
        )
    }
}
