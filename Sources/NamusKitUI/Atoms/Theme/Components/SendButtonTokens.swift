import SwiftUI

/// Values that change how send buttons look: the tone they're filled in and their size. ``SendButton`` draws with
/// them.
///
/// Every value is optional: nil keeps the theme's own.
///
/// ```swift
/// Composer()
///     .componentTokens(\.sendButton, SendButtonTokens(tone: .success))
/// ```
///
/// The colour is a tone, never a colour, so the theme's checks cover it (``Theme/verify(overrides:)``). Whatever the
/// values, the button takes taps over at least ``HitArea/minimumSize`` and shows the theme's focus ring.
public struct SendButtonTokens: Sendable, Hashable {
    /// The tone the button is filled in. Nil: the accent.
    public var tone: Tone?
    /// The button's size. Nil: large, the size of a composer's main button.
    public var controlSize: ControlSize?

    /// Creates send button tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - tone: The tone the button is filled in.
    ///   - controlSize: The button's size.
    public init(tone: Tone? = nil, controlSize: ControlSize? = nil) {
        self.tone = tone
        self.controlSize = controlSize
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: SendButtonTokens) -> SendButtonTokens {
        SendButtonTokens(tone: overrides.tone ?? tone, controlSize: overrides.controlSize ?? controlSize)
    }

    /// The tone the button is filled in.
    var resolvedTone: Tone {
        tone ?? .accent
    }

    /// The button's size.
    var resolvedControlSize: ControlSize {
        controlSize ?? .large
    }
}
