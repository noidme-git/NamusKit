import SwiftUI

/// Values that change how a file's card spaces its parts: its type's symbol, its name and the line about it, and the
/// transfer's control. ``FileCard`` draws with them; the control follows the transfer overlay's tokens.
///
/// Every value is optional: nil keeps the theme's own, worked out where the card is drawn. Lengths are in points at the
/// regular density, before the theme's density scales them.
///
/// ```swift
/// ConversationScreen()
///     .componentTokens(\.fileCard, FileCardTokens(spacing: 12))
/// ```
public struct FileCardTokens: Sendable, Hashable {
    /// The space between the card's parts. Nil: the theme's small space.
    public var spacing: CGFloat?

    /// Creates file card tokens; each value left out keeps the theme's.
    ///
    /// - Parameter spacing: The space between the card's parts.
    public init(spacing: CGFloat? = nil) {
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: FileCardTokens) -> FileCardTokens {
        FileCardTokens(spacing: overrides.spacing ?? spacing)
    }
}
