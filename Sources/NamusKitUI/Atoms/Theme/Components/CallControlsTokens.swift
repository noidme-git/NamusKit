import SwiftUI

/// Values that change how a call's controls look: the space between their tiles, and the tones that fill the controls
/// that answer a call and the ones that end it. ``CallControls`` draws with them; each tile takes ``ActionTileTokens``.
///
/// Every value is optional: nil keeps the theme's own, worked out where the controls are drawn. Lengths are in points
/// at the regular density, before the theme's density scales them.
///
/// ```swift
/// CallScreen()
///     .componentTokens(\.callControls, CallControlsTokens(spacing: 24, answerTone: .accent))
/// ```
///
/// The colours are tones, never colours, so the theme's checks cover them (``Theme/verify(overrides:)``). Whatever the
/// values, every tile takes taps over at least ``HitArea/minimumSize``.
public struct CallControlsTokens: Sendable, Hashable {
    /// The space between the tiles, across and down; the tiles of one row draw closer, down to the theme's extra small
    /// space, before they wrap. Nil: the theme's large space.
    public var spacing: CGFloat?
    /// The tone that fills Accept and Call again. Nil: success.
    public var answerTone: Tone?
    /// The tone that fills Decline and End call. Nil: danger.
    public var endTone: Tone?

    /// Creates call controls tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - spacing: The space between the tiles.
    ///   - answerTone: The tone that fills Accept and Call again.
    ///   - endTone: The tone that fills Decline and End call.
    public init(spacing: CGFloat? = nil, answerTone: Tone? = nil, endTone: Tone? = nil) {
        self.spacing = spacing
        self.answerTone = answerTone
        self.endTone = endTone
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: CallControlsTokens) -> CallControlsTokens {
        CallControlsTokens(
            spacing: overrides.spacing ?? spacing,
            answerTone: overrides.answerTone ?? answerTone,
            endTone: overrides.endTone ?? endTone
        )
    }
}
