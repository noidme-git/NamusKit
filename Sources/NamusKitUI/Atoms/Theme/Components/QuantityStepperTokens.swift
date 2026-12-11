import SwiftUI

/// Values that change how quantity steppers look: the size of their buttons, the role of their number, and the space
/// between their parts. ``QuantityStepper`` draws with them.
///
/// Every value is optional: nil keeps the theme's own, worked out where the stepper is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them. Whatever the values, its buttons take taps over at
/// least ``HitArea/minimumSize``.
///
/// ```swift
/// CartRow()
///     .componentTokens(\.quantityStepper, QuantityStepperTokens(controlSize: .mini))
/// ```
public struct QuantityStepperTokens: Sendable, Hashable {
    /// The control size of its minus and plus buttons. Nil: small.
    public var controlSize: ControlSize?
    /// The role its number takes. Nil: ``TextRole/label``.
    public var valueRole: TextRole?
    /// The space between the buttons and the number. Nil: the theme's extra-small space.
    public var spacing: CGFloat?

    /// Creates quantity stepper tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - controlSize: The control size of its buttons.
    ///   - valueRole: The role its number takes.
    ///   - spacing: The space between the buttons and the number.
    public init(controlSize: ControlSize? = nil, valueRole: TextRole? = nil, spacing: CGFloat? = nil) {
        self.controlSize = controlSize
        self.valueRole = valueRole
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: QuantityStepperTokens) -> QuantityStepperTokens {
        QuantityStepperTokens(
            controlSize: overrides.controlSize ?? controlSize,
            valueRole: overrides.valueRole ?? valueRole,
            spacing: overrides.spacing ?? spacing
        )
    }
}
