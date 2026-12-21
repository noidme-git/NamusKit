import SwiftUI

/// Values that change how step markers look: how wide they are. ``StepMarker`` draws with them, so the step bars and
/// timelines made of it take them too.
///
/// Every value is optional: nil keeps the kit's own. Unlike most components' lengths, the diameter is the same at every
/// density, as the number inside it is; it still grows with Dynamic Type, up to twice as wide.
///
/// ```swift
/// CheckoutSteps()
///     .componentTokens(\.stepMarker, StepMarkerTokens(diameter: 28))
/// ```
///
/// Whatever the value, the diameter never goes below 0. A marker narrower than its number shrinks the number to fit,
/// down to half its size, so leave room for two digits in the caption style.
public struct StepMarkerTokens: Sendable, Hashable {
    /// How wide a marker is at the default text size, in points, the same at every density. Nil: 24.
    public var diameter: CGFloat?

    /// Creates step marker tokens; each value left out keeps the kit's.
    ///
    /// - Parameter diameter: How wide a marker is at the default text size, in points.
    public init(diameter: CGFloat? = nil) {
        self.diameter = diameter
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: StepMarkerTokens) -> StepMarkerTokens {
        StepMarkerTokens(diameter: overrides.diameter ?? diameter)
    }
}
