import SwiftUI

/// Values that change how transfer overlays look: the tone of their progress ring and the size of their button.
/// ``TransferOverlay`` draws with them.
///
/// Every value is optional: nil keeps the theme's own.
///
/// ```swift
/// MediaGrid()
///     .componentTokens(\.transferOverlay, TransferOverlayTokens(controlSize: .regular))
/// ```
///
/// The colour is a tone, never a colour, so the theme's checks cover it (``Theme/verify(overrides:)``); the shade is
/// the theme's surface over media. Whatever the values, the button takes taps over at least ``HitArea/minimumSize``.
public struct TransferOverlayTokens: Sendable, Hashable {
    /// The tone the progress ring fills in. Nil: the accent.
    public var ringTone: Tone?
    /// The size of the button and the ring around it. Nil: large, so it reads over a photo.
    public var controlSize: ControlSize?

    /// Creates transfer overlay tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - ringTone: The tone the progress ring fills in.
    ///   - controlSize: The size of the button and the ring around it.
    public init(ringTone: Tone? = nil, controlSize: ControlSize? = nil) {
        self.ringTone = ringTone
        self.controlSize = controlSize
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: TransferOverlayTokens) -> TransferOverlayTokens {
        TransferOverlayTokens(
            ringTone: overrides.ringTone ?? ringTone,
            controlSize: overrides.controlSize ?? controlSize
        )
    }

    /// The tone the ring fills in.
    var resolvedRingTone: Tone {
        ringTone ?? .accent
    }

    /// The size of the button and its ring.
    var resolvedControlSize: ControlSize {
        controlSize ?? .large
    }
}
