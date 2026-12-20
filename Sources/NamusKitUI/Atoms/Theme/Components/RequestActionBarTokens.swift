import SwiftUI

/// Values that change how a request's action bars look: the space between the parts of their summary, such as where
/// the request stands and its time left. ``RequestActionBar`` draws with them; the bar around them takes
/// ``ActionBarTokens``.
///
/// Every value is optional: nil keeps the theme's own, worked out where the bar is drawn. Lengths are in points at the
/// regular density, before the theme's density scales them.
///
/// ```swift
/// ProfileScreen()
///     .componentTokens(\.requestActionBar, RequestActionBarTokens(spacing: 6))
/// ```
public struct RequestActionBarTokens: Sendable, Hashable {
    /// The space between the summary's parts: where the request stands, its time left, a failure, and the save
    /// toggle. Nil: the theme's extra-small space.
    public var spacing: CGFloat?

    /// Creates request bar tokens; each value left out keeps the theme's.
    ///
    /// - Parameter spacing: The space between the summary's parts.
    public init(spacing: CGFloat? = nil) {
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: RequestActionBarTokens) -> RequestActionBarTokens {
        RequestActionBarTokens(spacing: overrides.spacing ?? spacing)
    }
}
