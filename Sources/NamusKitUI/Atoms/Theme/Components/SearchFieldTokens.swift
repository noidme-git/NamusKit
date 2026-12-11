import SwiftUI

/// Values that change how search fields look: the symbol before the words and the symbol of the clear button.
/// ``SearchField`` draws with them; its surface is the theme's ``SurfaceRole/field``.
///
/// Every value is optional: nil keeps the theme's own, worked out where the field is drawn.
///
/// ```swift
/// Toolbar()
///     .componentTokens(\.searchField, SearchFieldTokens(searchSymbol: "sparkle.magnifyingglass"))
/// ```
public struct SearchFieldTokens: Sendable, Hashable {
    /// The SF Symbol before the words. Nil: a magnifying glass, "magnifyingglass".
    public var searchSymbol: String?
    /// The SF Symbol of the button that clears the words. Nil: a filled circle with an X, "xmark.circle.fill".
    public var clearSymbol: String?

    /// Creates search field tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - searchSymbol: The SF Symbol before the words.
    ///   - clearSymbol: The SF Symbol of the button that clears the words.
    public init(searchSymbol: String? = nil, clearSymbol: String? = nil) {
        self.searchSymbol = searchSymbol
        self.clearSymbol = clearSymbol
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: SearchFieldTokens) -> SearchFieldTokens {
        SearchFieldTokens(
            searchSymbol: overrides.searchSymbol ?? searchSymbol,
            clearSymbol: overrides.clearSymbol ?? clearSymbol
        )
    }
}
