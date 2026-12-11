import SwiftUI

/// Values that change how rating pickers look: the space between their symbols, how large the symbols are, and the
/// tone the chosen ones fill with. ``RatingPicker`` draws with them.
///
/// Every value is optional: nil keeps the theme's own, worked out where the picker is drawn. The space is in points at
/// the regular density, before the theme's density scales it.
///
/// ```swift
/// ReviewForm()
///     .componentTokens(\.ratingPicker, RatingPickerTokens(symbolSize: .display, tone: .accent))
/// ```
///
/// The colour is a tone, never a colour, so the theme's checks cover it (``Theme/verify(overrides:)``). Whatever the
/// values, the picker takes taps over at least ``HitArea/minimumSize`` and shows the theme's focus ring.
public struct RatingPickerTokens: Sendable, Hashable {
    /// The space between the symbols. Nil: the theme's extra-small space.
    public var spacing: CGFloat?
    /// How large the symbols are. Nil: ``RatingSymbol/Size/input``.
    public var symbolSize: RatingSymbol.Size?
    /// The tone the chosen symbols fill with. Nil: warning's, the amber stars are usually drawn in.
    public var tone: Tone?

    /// Creates rating picker tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - spacing: The space between the symbols.
    ///   - symbolSize: How large the symbols are.
    ///   - tone: The tone the chosen symbols fill with.
    public init(spacing: CGFloat? = nil, symbolSize: RatingSymbol.Size? = nil, tone: Tone? = nil) {
        self.spacing = spacing
        self.symbolSize = symbolSize
        self.tone = tone
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: RatingPickerTokens) -> RatingPickerTokens {
        RatingPickerTokens(
            spacing: overrides.spacing ?? spacing,
            symbolSize: overrides.symbolSize ?? symbolSize,
            tone: overrides.tone ?? tone
        )
    }

    /// The space between the symbols in `theme`.
    func spacing(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.densityLength(spacing, otherwise: theme.spacing.xSmall, in: theme)
    }

    /// The symbols' size.
    var resolvedSymbolSize: RatingSymbol.Size {
        symbolSize ?? .input
    }

    /// The tone the chosen symbols fill with.
    var resolvedTone: Tone {
        tone ?? .warning
    }
}
