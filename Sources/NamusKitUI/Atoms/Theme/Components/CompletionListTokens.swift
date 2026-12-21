import SwiftUI

/// Values that change how far a list of completions floating by a field reaches before its rows scroll.
/// ``SwiftUI/View/completionList(isPresented:items:edge:onChoose:row:)`` draws with them.
///
/// Every value is optional: nil keeps the theme's own. The height is in points as drawn, whatever the theme's density:
/// it keeps the list to the room on screen past its field, which doesn't grow with the density.
///
/// ```swift
/// ConversationScreen()
///     .componentTokens(\.completionList, CompletionListTokens(maximumHeight: 160))
/// ```
public struct CompletionListTokens: Sendable, Hashable {
    /// The most the list reaches past its field; past it, its rows scroll. Nil: 240 points, which keeps a list over a
    /// composer clear of a phone's navigation bar while the keyboard is up.
    public var maximumHeight: CGFloat?

    /// Creates completion list tokens; a value left out keeps the theme's.
    ///
    /// - Parameter maximumHeight: The most the list reaches past its field, in points.
    public init(maximumHeight: CGFloat? = nil) {
        self.maximumHeight = maximumHeight
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: CompletionListTokens) -> CompletionListTokens {
        CompletionListTokens(maximumHeight: overrides.maximumHeight ?? maximumHeight)
    }
}
