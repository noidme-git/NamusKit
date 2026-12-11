import SwiftUI

/// Values that change how reaction pickers look: the text style their emoji are sized to and the space between them.
/// ``ReactionPicker`` draws with them.
///
/// Every value is optional: nil keeps the theme's own. The space is in points at the regular density, before the
/// theme's density scales it.
///
/// ```swift
/// Conversation()
///     .componentTokens(\.reactionPicker, ReactionPickerTokens(emojiTextStyle: .title))
/// ```
///
/// The picker's colours are the floating surface's and the selected chip's, which the theme's checks cover
/// (``Theme/verify(overrides:)``). Whatever the values, each choice takes taps over at least ``HitArea/minimumSize``.
public struct ReactionPickerTokens: Sendable, Hashable {
    /// The text style each emoji or symbol is sized to, growing with Dynamic Type. Nil: `title2`.
    public var emojiTextStyle: Font.TextStyle?
    /// The space between the choices. Nil: the theme's extra-small space.
    public var spacing: CGFloat?

    /// Creates reaction picker tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - emojiTextStyle: The text style each emoji or symbol is sized to.
    ///   - spacing: The space between the choices.
    public init(emojiTextStyle: Font.TextStyle? = nil, spacing: CGFloat? = nil) {
        self.emojiTextStyle = emojiTextStyle
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: ReactionPickerTokens) -> ReactionPickerTokens {
        ReactionPickerTokens(
            emojiTextStyle: overrides.emojiTextStyle ?? emojiTextStyle,
            spacing: overrides.spacing ?? spacing
        )
    }

    /// The text style the choices are sized to.
    var resolvedEmojiTextStyle: Font.TextStyle {
        emojiTextStyle ?? .title2
    }

    /// The space between the choices in `theme`.
    func spacing(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.densityLength(spacing, otherwise: theme.spacing.xSmall, in: theme)
    }
}
