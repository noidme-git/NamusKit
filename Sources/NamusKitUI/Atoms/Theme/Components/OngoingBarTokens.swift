import SwiftUI

/// Values that change how the bar for something still going on looks, such as a call the person left the screen of:
/// the space around and between its parts. ``OngoingBar`` draws with them.
///
/// Every value is optional: nil keeps the theme's own. The space is in points at the regular density, before the
/// theme's density scales it.
///
/// ```swift
/// AppRoot()
///     .componentTokens(\.ongoingBar, OngoingBarTokens(padding: 10))
/// ```
public struct OngoingBarTokens: Sendable, Hashable {
    /// The space around the bar's parts and between them. Nil: the theme's small space.
    public var padding: CGFloat?

    /// Creates ongoing bar tokens; a value left out keeps the theme's.
    ///
    /// - Parameter padding: The space around the bar's parts and between them.
    public init(padding: CGFloat? = nil) {
        self.padding = padding
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: OngoingBarTokens) -> OngoingBarTokens {
        OngoingBarTokens(padding: overrides.padding ?? padding)
    }
}
