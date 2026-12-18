import SwiftUI

/// Values that change how a slot picker lays out: the space between its days and the shown day's windows.
/// ``SlotPicker`` draws with them; its chips take their look from ``ChipTokens``, and their spacing from
/// ``ChipGroupTokens``.
///
/// Every value is optional: nil keeps the theme's own, worked out where the picker is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them.
///
/// ```swift
/// CheckoutPage()
///     .componentTokens(\.slotPicker, SlotPickerTokens(spacing: 24))
/// ```
public struct SlotPickerTokens: Sendable, Hashable {
    /// The space between the days and the windows of the day shown. Nil: the theme's medium space.
    public var spacing: CGFloat?

    /// Creates slot picker tokens; each value left out keeps the theme's.
    ///
    /// - Parameter spacing: The space between the days and the windows of the day shown.
    public init(spacing: CGFloat? = nil) {
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: SlotPickerTokens) -> SlotPickerTokens {
        SlotPickerTokens(spacing: overrides.spacing ?? spacing)
    }
}
