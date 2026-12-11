import SwiftUI

/// Values that change how jump buttons look: the tone of their count and the button's size. ``JumpButton`` draws with
/// them.
///
/// Every value is optional: nil keeps the theme's own.
///
/// ```swift
/// Conversation()
///     .componentTokens(\.jumpButton, JumpButtonTokens(badgeTone: .success))
/// ```
///
/// The colour is a tone, never a colour, so the theme's checks cover it (``Theme/verify(overrides:)``); the button is
/// on the theme's floating surface. Whatever the values, it takes taps over at least ``HitArea/minimumSize``.
public struct JumpButtonTokens: Sendable, Hashable {
    /// The tone the count of new items is drawn in. Nil: the accent.
    public var badgeTone: Tone?
    /// The button's size. Nil: regular.
    public var controlSize: ControlSize?

    /// Creates jump button tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - badgeTone: The tone the count of new items is drawn in.
    ///   - controlSize: The button's size.
    public init(badgeTone: Tone? = nil, controlSize: ControlSize? = nil) {
        self.badgeTone = badgeTone
        self.controlSize = controlSize
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: JumpButtonTokens) -> JumpButtonTokens {
        JumpButtonTokens(
            badgeTone: overrides.badgeTone ?? badgeTone,
            controlSize: overrides.controlSize ?? controlSize
        )
    }

    /// The tone of the count.
    var resolvedBadgeTone: Tone {
        badgeTone ?? .accent
    }

    /// The button's size.
    var resolvedControlSize: ControlSize {
        controlSize ?? .regular
    }
}
