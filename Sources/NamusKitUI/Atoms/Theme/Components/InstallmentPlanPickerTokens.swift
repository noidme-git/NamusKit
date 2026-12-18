import SwiftUI

/// Values that change how an installment plan picker lays out a plan: the space between the lines of its row.
/// ``InstallmentPlanPicker`` draws with them; its group, rows and marks take their look from ``ChoiceGroupTokens``.
///
/// Every value is optional: nil keeps the theme's own, worked out where the picker is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them.
///
/// ```swift
/// CheckoutPage()
///     .componentTokens(\.installmentPlanPicker, InstallmentPlanPickerTokens(lineSpacing: 6))
/// ```
public struct InstallmentPlanPickerTokens: Sendable, Hashable {
    /// The space between the lines of a plan's row: its name, its payment and its facts. Nil: the theme's
    /// extra-extra-small space.
    public var lineSpacing: CGFloat?

    /// Creates installment plan picker tokens; each value left out keeps the theme's.
    ///
    /// - Parameter lineSpacing: The space between the lines of a plan's row.
    public init(lineSpacing: CGFloat? = nil) {
        self.lineSpacing = lineSpacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: InstallmentPlanPickerTokens) -> InstallmentPlanPickerTokens {
        InstallmentPlanPickerTokens(lineSpacing: overrides.lineSpacing ?? lineSpacing)
    }
}
