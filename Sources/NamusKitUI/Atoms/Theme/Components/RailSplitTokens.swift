import SwiftUI

/// Values that change how a rail of choices shares its split with the pane beside it. ``RailSplit`` draws with them.
///
/// Every value is optional: nil keeps the theme's own. The share is of the split's width, and the theme's narrowest
/// grid column still caps the rail, so it holds at every density and text size.
///
/// ```swift
/// CategoryScreen()
///     .componentTokens(\.railSplit, RailSplitTokens(railShare: 0.3))
/// ```
public struct RailSplitTokens: Sendable, Hashable {
    /// How much of the split's width the rail takes, from 0 to 1, before the theme's narrowest grid column caps it.
    /// Nil: a quarter, so a phone held upright keeps most of its width for the pane.
    public var railShare: CGFloat?

    /// Creates rail split tokens; a value left out keeps the theme's.
    ///
    /// - Parameter railShare: How much of the split's width the rail takes, from 0 to 1.
    public init(railShare: CGFloat? = nil) {
        self.railShare = railShare
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: RailSplitTokens) -> RailSplitTokens {
        RailSplitTokens(railShare: overrides.railShare ?? railShare)
    }

    /// The standard share of the split the rail takes: a quarter.
    static let standardRailShare: CGFloat = 0.25
}
