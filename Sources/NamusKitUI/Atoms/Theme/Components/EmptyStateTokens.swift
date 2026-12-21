import SwiftUI

/// Values that change how empty states look: the symbol they show when something failed, the size of their retry
/// button, and the side of the app's illustration. ``EmptyState`` draws with them.
///
/// Every value is optional: nil keeps the theme's own, worked out where the empty state is drawn. Lengths are in points
/// at the regular density, before the theme's density scales them. Whatever the values, the retry button takes taps
/// over at least ``HitArea/minimumSize``, and an illustration is half its side at the accessibility text sizes and
/// gone at the largest, so the words keep the room.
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
    /// The side of the square the app's illustration fits in. Nil: 160 points.
    public var illustrationSide: CGFloat?

    /// Creates empty state tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - failureSymbol: The SF Symbol of a failure that doesn't name its own.
    ///   - retryControlSize: The control size of the retry button.
    ///   - illustrationSide: The side of the square the app's illustration fits in.
    public init(failureSymbol: String? = nil, retryControlSize: ControlSize? = nil, illustrationSide: CGFloat? = nil) {
        self.failureSymbol = failureSymbol
        self.retryControlSize = retryControlSize
        self.illustrationSide = illustrationSide
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: EmptyStateTokens) -> EmptyStateTokens {
        EmptyStateTokens(
            failureSymbol: overrides.failureSymbol ?? failureSymbol,
            retryControlSize: overrides.retryControlSize ?? retryControlSize,
            illustrationSide: overrides.illustrationSide ?? illustrationSide
        )
    }

    /// The standard side of an illustration's square, in points at the regular density.
    static let standardIllustrationSide: CGFloat = 160
}
