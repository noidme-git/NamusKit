import SwiftUI

/// Values that change how send buttons look and how long their holds take: the tone they're filled in, their size,
/// how long Send is held to send later, and the shortest recording kept. ``SendButton`` draws and responds with them.
///
/// Every value is optional: nil keeps the theme's own.
///
/// ```swift
/// Composer()
///     .componentTokens(\.sendButton, SendButtonTokens(tone: .success, shortestRecording: .seconds(1)))
/// ```
///
/// The colour is a tone, never a colour, so the theme's checks cover it (``Theme/verify(overrides:)``). Whatever the
/// values, the button takes taps over at least ``HitArea/minimumSize`` and shows the theme's focus ring, and a duration
/// below zero counts as zero.
public struct SendButtonTokens: Sendable, Hashable {
    /// The tone the button is filled in. Nil: the accent.
    public var tone: Tone?
    /// The button's size. Nil: large, the size of a composer's main button.
    public var controlSize: ControlSize?
    /// How long Send is held before letting go asks to send later. Nil: the kit's long press, half a second.
    public var scheduleHold: Duration?
    /// The shortest recording kept; a shorter one is cancelled as too short. Nil: the kit's long press, half a second,
    /// since a press shorter than a hold is a tap.
    public var shortestRecording: Duration?

    /// Creates send button tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - tone: The tone the button is filled in.
    ///   - controlSize: The button's size.
    ///   - scheduleHold: How long Send is held before letting go asks to send later.
    ///   - shortestRecording: The shortest recording kept.
    public init(
        tone: Tone? = nil,
        controlSize: ControlSize? = nil,
        scheduleHold: Duration? = nil,
        shortestRecording: Duration? = nil
    ) {
        self.tone = tone
        self.controlSize = controlSize
        self.scheduleHold = scheduleHold
        self.shortestRecording = shortestRecording
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: SendButtonTokens) -> SendButtonTokens {
        SendButtonTokens(
            tone: overrides.tone ?? tone,
            controlSize: overrides.controlSize ?? controlSize,
            scheduleHold: overrides.scheduleHold ?? scheduleHold,
            shortestRecording: overrides.shortestRecording ?? shortestRecording
        )
    }

    /// The tone the button is filled in.
    var resolvedTone: Tone {
        tone ?? .accent
    }

    /// The button's size.
    var resolvedControlSize: ControlSize {
        controlSize ?? .large
    }

    /// How long Send is held to send later, in seconds.
    var resolvedScheduleHold: TimeInterval {
        TokenSafety.seconds(scheduleHold ?? LongPress.duration)
    }

    /// The shortest recording kept, in seconds.
    var resolvedShortestRecording: TimeInterval {
        TokenSafety.seconds(shortestRecording ?? LongPress.duration)
    }
}
