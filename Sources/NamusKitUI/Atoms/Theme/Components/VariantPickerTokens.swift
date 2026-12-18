import SwiftUI

/// Values that change how a variant picker lays out: the space between its dimensions. ``VariantPicker`` draws with
/// them; its swatches and chips take their look from their own pickers' tokens.
///
/// Every value is optional: nil keeps the theme's own, worked out where the picker is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them.
///
/// ```swift
/// ProductPage()
///     .componentTokens(\.variantPicker, VariantPickerTokens(spacing: 24))
/// ```
public struct VariantPickerTokens: Sendable, Hashable {
    /// The space between one dimension and the next. Nil: the theme's medium space.
    public var spacing: CGFloat?

    /// Creates variant picker tokens; each value left out keeps the theme's.
    ///
    /// - Parameter spacing: The space between one dimension and the next.
    public init(spacing: CGFloat? = nil) {
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: VariantPickerTokens) -> VariantPickerTokens {
        VariantPickerTokens(spacing: overrides.spacing ?? spacing)
    }
}
