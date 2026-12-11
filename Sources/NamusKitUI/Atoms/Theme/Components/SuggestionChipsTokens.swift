import SwiftUI

/// Values that change how suggestion chips look: the symbol before each and the space between them.
/// ``SuggestionChips`` draws with them, each chip as ``ChipTokens`` say.
///
/// Every value is optional: nil keeps the theme's own, worked out where the chips are drawn. Lengths are in points at
/// the regular density, before the theme's density scales them.
///
/// ```swift
/// Composer()
///     .componentTokens(\.suggestionChips, SuggestionChipsTokens(symbol: "sparkles"))
/// ```
public struct SuggestionChipsTokens: Sendable, Hashable {
    /// The SF Symbol before each suggestion. Nil: none.
    public var symbol: String?
    /// The space between the chips. Nil: the theme's small space.
    public var spacing: CGFloat?

    /// Creates suggestion chips tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - symbol: The SF Symbol before each suggestion.
    ///   - spacing: The space between the chips.
    public init(symbol: String? = nil, spacing: CGFloat? = nil) {
        self.symbol = symbol
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: SuggestionChipsTokens) -> SuggestionChipsTokens {
        SuggestionChipsTokens(symbol: overrides.symbol ?? symbol, spacing: overrides.spacing ?? spacing)
    }
}
