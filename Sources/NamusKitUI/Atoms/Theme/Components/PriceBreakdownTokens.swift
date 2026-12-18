import SwiftUI

/// Values that change how price breakdowns look: the space around their rows and between them, and the tone of what
/// the person saves. ``PriceBreakdown`` draws with them; each row takes its own look from ``FactRowTokens``.
///
/// Every value is optional: nil keeps the theme's own, worked out where the breakdown is drawn. Lengths are in points
/// at the regular density, before the theme's density scales them.
///
/// ```swift
/// CartSummary()
///     .componentTokens(\.priceBreakdown, PriceBreakdownTokens(savingsTone: .accent))
/// ```
public struct PriceBreakdownTokens: Sendable, Hashable {
    /// The space around the rows, inside the card. Nil: the theme's medium space.
    public var padding: CGFloat?
    /// The space between rows. Nil: the theme's small space.
    public var rowSpacing: CGFloat?
    /// The tone of what the person saves. Nil: success.
    public var savingsTone: Tone?

    /// Creates price breakdown tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - padding: The space around the rows.
    ///   - rowSpacing: The space between rows.
    ///   - savingsTone: The tone of what the person saves.
    public init(padding: CGFloat? = nil, rowSpacing: CGFloat? = nil, savingsTone: Tone? = nil) {
        self.padding = padding
        self.rowSpacing = rowSpacing
        self.savingsTone = savingsTone
    }

    /// The tone of what the person saves.
    var resolvedSavingsTone: Tone {
        savingsTone ?? .success
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: PriceBreakdownTokens) -> PriceBreakdownTokens {
        PriceBreakdownTokens(
            padding: overrides.padding ?? padding,
            rowSpacing: overrides.rowSpacing ?? rowSpacing,
            savingsTone: overrides.savingsTone ?? savingsTone
        )
    }
}
