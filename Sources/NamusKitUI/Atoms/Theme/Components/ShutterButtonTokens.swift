import SwiftUI

/// Values that change how shutter buttons look and act: their size, how long a press must last before it records
/// video, and the tone of the recording mark and ring. ``ShutterButton`` draws with them.
///
/// Every value is optional: nil keeps the theme's own.
///
/// ```swift
/// CameraScreen()
///     .componentTokens(\.shutterButton, ShutterButtonTokens(holdDuration: .milliseconds(300)))
/// ```
///
/// The button is as wide as a ring of its control size, which the theme's sizes give
/// (``Theme/Sizes/ringDiameter(_:)``), so its recording ring fits it exactly, and it grows with Dynamic Type as rings
/// do. The colour is a tone, never a colour, so the theme's checks cover it (``Theme/verify(overrides:)``). While it
/// records, the mark turns from a disc into a square and a ring counts, so recording never shows by colour alone.
/// Whatever the values, the button takes taps over at least ``HitArea/minimumSize``.
public struct ShutterButtonTokens: Sendable, Hashable {
    /// The control size whose ring the button is as wide as. Nil: extra large.
    public var controlSize: ControlSize?
    /// How long a press must last before it starts a video. Nil: half a second.
    public var holdDuration: Duration?
    /// The tone of the recording mark and ring. Nil: danger.
    public var recordingTone: Tone?

    /// Creates shutter button tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - controlSize: The control size whose ring the button is as wide as.
    ///   - holdDuration: How long a press must last before it starts a video.
    ///   - recordingTone: The tone of the recording mark and ring.
    public init(controlSize: ControlSize? = nil, holdDuration: Duration? = nil, recordingTone: Tone? = nil) {
        self.controlSize = controlSize
        self.holdDuration = holdDuration
        self.recordingTone = recordingTone
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: ShutterButtonTokens) -> ShutterButtonTokens {
        ShutterButtonTokens(
            controlSize: overrides.controlSize ?? controlSize,
            holdDuration: overrides.holdDuration ?? holdDuration,
            recordingTone: overrides.recordingTone ?? recordingTone
        )
    }

    /// The control size whose ring the button is as wide as.
    var resolvedControlSize: ControlSize {
        controlSize ?? .extraLarge
    }

    /// The button's width in `theme`, while text is drawn at `textScale` times its default size: a ring's of its
    /// control size, never under the smallest side a control takes taps over.
    func diameter(in theme: ResolvedTheme, textScale: CGFloat) -> CGFloat {
        max(RingMetrics.side(resolvedControlSize, sizes: theme.sizes, textScale: textScale), HitArea.minimumSize)
    }

    /// How long a press must last before it records: a tenth of a second at least, so a tap still takes a photo.
    var resolvedHoldDuration: Duration {
        max(holdDuration ?? .milliseconds(500), .milliseconds(100))
    }

    /// The tone of the recording mark and ring.
    var resolvedRecordingTone: Tone {
        recordingTone ?? .danger
    }
}
