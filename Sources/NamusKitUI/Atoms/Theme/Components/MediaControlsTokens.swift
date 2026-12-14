import SwiftUI

/// Values that change how a video's or a piece of audio's controls are laid out and step: the space between the
/// buttons and the position, and how far a swipe or an arrow key moves the position. ``MediaControls`` draws and
/// responds with them; its buttons take their look from ``IconButtonTokens``, and its scrubber from
/// ``RangeSliderTokens``.
///
/// Every value is optional: nil keeps the theme's own. The space is in points at the regular density, before the
/// theme's density scales it; a step moves at least a second.
///
/// ```swift
/// Player()
///     .componentTokens(\.mediaControls, MediaControlsTokens(skipInterval: .seconds(10)))
/// ```
public struct MediaControlsTokens: Sendable, Hashable {
    /// The space between the buttons and the position. Nil: the theme's small space.
    public var spacing: CGFloat?
    /// How far a swipe up or down, or an arrow key, moves the position, in whole seconds. Nil: 5 seconds.
    public var skipInterval: Duration?

    /// Creates media controls tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - spacing: The space between the buttons and the position.
    ///   - skipInterval: How far a swipe or an arrow key moves the position.
    public init(spacing: CGFloat? = nil, skipInterval: Duration? = nil) {
        self.spacing = spacing
        self.skipInterval = skipInterval
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: MediaControlsTokens) -> MediaControlsTokens {
        MediaControlsTokens(
            spacing: overrides.spacing ?? spacing,
            skipInterval: overrides.skipInterval ?? skipInterval
        )
    }

    /// The space between the controls' parts in `theme`.
    func spacing(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.spacing(spacing, in: theme, standard: theme.spacing.small)
    }

    /// How far a swipe or an arrow key moves the position, in whole seconds: at least one.
    var resolvedSkipSeconds: Int {
        max(Int(TokenSafety.seconds(skipInterval ?? .seconds(5)).rounded()), 1)
    }
}
