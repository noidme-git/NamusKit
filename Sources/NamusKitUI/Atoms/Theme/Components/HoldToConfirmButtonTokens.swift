import SwiftUI

/// Values that change how hold-to-confirm buttons look: their size, the symbol in their ring, and the space between
/// the ring and the title. ``HoldToConfirmButton`` draws with them.
///
/// Every value is optional: nil keeps the theme's own, worked out where the button is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them. Whatever the values, the button takes presses over at
/// least ``HitArea/minimumSize``.
///
/// ```swift
/// SafetyScreen()
///     .componentTokens(\.holdToConfirmButton, HoldToConfirmButtonTokens(symbol: "sos"))
/// ```
public struct HoldToConfirmButtonTokens: Sendable, Hashable {
    /// The control size of the button. Nil: large.
    public var controlSize: ControlSize?
    /// The SF Symbol inside the ring. Nil: none, the ring alone.
    public var symbol: String?
    /// The space between the ring and the title. Nil: the theme's small space.
    public var spacing: CGFloat?

    /// Creates hold-to-confirm button tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - controlSize: The control size of the button.
    ///   - symbol: The SF Symbol inside the ring.
    ///   - spacing: The space between the ring and the title.
    public init(controlSize: ControlSize? = nil, symbol: String? = nil, spacing: CGFloat? = nil) {
        self.controlSize = controlSize
        self.symbol = symbol
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: HoldToConfirmButtonTokens) -> HoldToConfirmButtonTokens {
        HoldToConfirmButtonTokens(
            controlSize: overrides.controlSize ?? controlSize,
            symbol: overrides.symbol ?? symbol,
            spacing: overrides.spacing ?? spacing
        )
    }
}
