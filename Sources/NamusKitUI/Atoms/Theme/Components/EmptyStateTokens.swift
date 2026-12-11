import SwiftUI

/// Values that change how empty states look when something failed: the symbol they show, and the size of their retry
/// button. ``EmptyState`` draws with them.
///
/// Every value is optional: nil keeps the theme's own, worked out where the empty state is drawn. Whatever the values,
/// the retry button takes taps over at least ``HitArea/minimumSize``.
///
/// ```swift
/// Feed()
///     .componentTokens(\.emptyState, EmptyStateTokens(failureSymbol: "wifi.exclamationmark"))
/// ```
public struct EmptyStateTokens: Sendable, Hashable {
    /// The SF Symbol of a failure that doesn't name its own. Nil: "exclamationmark.triangle".
    public var failureSymbol: String?
    /// The control size of the retry button. Nil: regular.
    public var retryControlSize: ControlSize?

    /// Creates empty state tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - failureSymbol: The SF Symbol of a failure that doesn't name its own.
    ///   - retryControlSize: The control size of the retry button.
    public init(failureSymbol: String? = nil, retryControlSize: ControlSize? = nil) {
        self.failureSymbol = failureSymbol
        self.retryControlSize = retryControlSize
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: EmptyStateTokens) -> EmptyStateTokens {
        EmptyStateTokens(
            failureSymbol: overrides.failureSymbol ?? failureSymbol,
            retryControlSize: overrides.retryControlSize ?? retryControlSize
        )
    }
}
