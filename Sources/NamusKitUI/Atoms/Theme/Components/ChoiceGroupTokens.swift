import SwiftUI

/// Values that change how choice groups lay out their rows: the space under the title and beside each row's mark, and
/// the space around each row's content. ``ChoiceGroup`` draws with them; its card takes the theme's card surface.
///
/// Every value is optional: nil keeps the theme's own, worked out where the group is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them.
///
/// ```swift
/// CheckoutPayment()
///     .componentTokens(\.choiceGroup, ChoiceGroupTokens(padding: 12))
/// ```
public struct ChoiceGroupTokens: Sendable, Hashable {
    /// The space under the title, and between each row's mark and its content. Nil: the theme's small space.
    public var spacing: CGFloat?
    /// The space around each row's content, inside the card. Nil: the theme's medium space.
    public var padding: CGFloat?

    /// Creates choice group tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - spacing: The space under the title, and beside each row's mark.
    ///   - padding: The space around each row's content.
    public init(spacing: CGFloat? = nil, padding: CGFloat? = nil) {
        self.spacing = spacing
        self.padding = padding
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: ChoiceGroupTokens) -> ChoiceGroupTokens {
        ChoiceGroupTokens(
            spacing: overrides.spacing ?? spacing,
            padding: overrides.padding ?? padding
        )
    }
}
