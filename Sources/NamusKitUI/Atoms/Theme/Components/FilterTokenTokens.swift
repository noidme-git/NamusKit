import SwiftUI

/// Values that change how filter tokens look: the tone of their chip and the symbol of their remove button.
/// ``FilterToken`` draws with them; its chip takes the rest of its look from ``ChipTokens``.
///
/// Every value is optional: nil keeps the theme's own, worked out where the token is drawn.
///
/// ```swift
/// AppliedFilters()
///     .componentTokens(\.filterToken, FilterTokenTokens(tone: .accent))
/// ```
///
/// The chip's colour is a tone, never a colour, so the theme's checks cover it (``Theme/verify(overrides:)``).
public struct FilterTokenTokens: Sendable, Hashable {
    /// The tone the token's chip is drawn in. Nil: the accent, the colour of what's applied.
    public var tone: Tone?
    /// The SF Symbol of its remove button. Nil: an X, "xmark".
    public var removeSymbol: String?

    /// Creates filter token tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - tone: The tone the token's chip is drawn in.
    ///   - removeSymbol: The SF Symbol of its remove button.
    public init(tone: Tone? = nil, removeSymbol: String? = nil) {
        self.tone = tone
        self.removeSymbol = removeSymbol
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: FilterTokenTokens) -> FilterTokenTokens {
        FilterTokenTokens(tone: overrides.tone ?? tone, removeSymbol: overrides.removeSymbol ?? removeSymbol)
    }
}
