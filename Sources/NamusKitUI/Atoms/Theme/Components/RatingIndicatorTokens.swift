import SwiftUI

/// Values that change how rating indicators look: the symbol they draw, its tone, and the space between their parts.
/// ``RatingIndicator`` draws with them.
///
/// Every value is optional: nil keeps the theme's own, worked out where the indicator is drawn. Lengths are in points
/// at the regular density, before the theme's density scales them.
///
/// ```swift
/// ProfileCard()
///     .componentTokens(\.ratingIndicator, RatingIndicatorTokens(systemImage: "heart", symbolTone: .danger))
/// ```
///
/// The symbol's colour is a tone, never a colour, so the theme's checks cover it (``Theme/verify(overrides:)``).
public struct RatingIndicatorTokens: Sendable, Hashable {
    /// The SF Symbol each rating is drawn with, by the name of its outline. Nil: a star.
    public var systemImage: String?
    /// The tone the filled part of each symbol takes. Nil: warning's, the amber stars are usually drawn in.
    public var symbolTone: Tone?
    /// The space between the symbols, the average and the count. Nil: the theme's extra-small space.
    public var spacing: CGFloat?

    /// Creates rating indicator tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - systemImage: The SF Symbol each rating is drawn with.
    ///   - symbolTone: The tone the filled part of each symbol takes.
    ///   - spacing: The space between the symbols, the average and the count.
    public init(systemImage: String? = nil, symbolTone: Tone? = nil, spacing: CGFloat? = nil) {
        self.systemImage = systemImage
        self.symbolTone = symbolTone
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: RatingIndicatorTokens) -> RatingIndicatorTokens {
        RatingIndicatorTokens(
            systemImage: overrides.systemImage ?? systemImage,
            symbolTone: overrides.symbolTone ?? symbolTone,
            spacing: overrides.spacing ?? spacing
        )
    }
}
