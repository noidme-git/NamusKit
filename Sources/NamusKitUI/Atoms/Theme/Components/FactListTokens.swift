import SwiftUI

/// Values that change how fact lists lay out their facts: the space around them inside the card, and between rows.
/// ``FactList`` draws with them; each row takes its own look from ``FactRowTokens``.
///
/// Every value is optional: nil keeps the theme's own, worked out where the list is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them.
///
/// ```swift
/// ProductDetails()
///     .componentTokens(\.factList, FactListTokens(rowSpacing: 12))
/// ```
public struct FactListTokens: Sendable, Hashable {
    /// The space around the header and the rows, inside the card. Nil: the theme's medium space.
    public var padding: CGFloat?
    /// The space between the header and each row, either side of the separators. Nil: the theme's small space.
    public var rowSpacing: CGFloat?

    /// Creates fact list tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - padding: The space around the header and the rows.
    ///   - rowSpacing: The space between rows.
    public init(padding: CGFloat? = nil, rowSpacing: CGFloat? = nil) {
        self.padding = padding
        self.rowSpacing = rowSpacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: FactListTokens) -> FactListTokens {
        FactListTokens(
            padding: overrides.padding ?? padding,
            rowSpacing: overrides.rowSpacing ?? rowSpacing
        )
    }
}
