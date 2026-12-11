import SwiftUI

/// Values that change how shutter buttons look and act: their diameter, how long a press must last before it records
/// video, and the tone of the recording mark. ``ShutterButton`` draws with them.
///
/// Every value is optional: nil keeps the theme's own. The diameter is in points at the regular density, before the
/// theme's density scales it.
///
/// ```swift
/// CameraScreen()
///     .componentTokens(\.shutterButton, ShutterButtonTokens(diameter: 88))
/// ```
///
/// The colour is a tone, never a colour, so the theme's checks cover it (``Theme/verify(overrides:)``). While it
/// records, the mark turns from a disc into a square and a ring counts, so recording never shows by colour alone.
/// Whatever the values, the button takes taps over at least ``HitArea/minimumSize``.
public struct ShutterButtonTokens: Sendable, Hashable {
    /// The diameter of the button, in points. Nil: 72 points.
    public var diameter: CGFloat?
    /// How long a press must last before it starts a video. Nil: half a second.
    public var holdDuration: Duration?
    /// The tone of the recording mark and ring. Nil: danger.
    public var recordingTone: Tone?

    /// Creates shutter button tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - diameter: The diameter of the button, in points.
    ///   - holdDuration: How long a press must last before it starts a video.
    ///   - recordingTone: The tone of the recording mark and ring.
    public init(diameter: CGFloat? = nil, holdDuration: Duration? = nil, recordingTone: Tone? = nil) {
        self.diameter = diameter
        self.holdDuration = holdDuration
        self.recordingTone = recordingTone
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: ShutterButtonTokens) -> ShutterButtonTokens {
        ShutterButtonTokens(
            diameter: overrides.diameter ?? diameter,
            holdDuration: overrides.holdDuration ?? holdDuration,
            recordingTone: overrides.recordingTone ?? recordingTone
        )
    }

    /// The button's diameter in `theme`: never under the smallest side a control takes taps over.
    func diameter(in theme: ResolvedTheme) -> CGFloat {
        max(Spacing.onGrid(TokenSafety.length(diameter ?? 72) * theme.density.scale), HitArea.minimumSize)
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
