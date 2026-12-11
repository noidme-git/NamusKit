import SwiftUI

/// Values that change how completeness cards look: the tone of their ring while there's more to do and once it's
/// done, how large the ring is, and the space between the ring and the words. ``CompletenessCard`` draws with them.
///
/// Every value is optional: nil keeps the theme's own. The space is in points at the regular density, before the
/// theme's density scales it.
///
/// ```swift
/// ProfileScreen()
///     .componentTokens(\.completenessCard, CompletenessCardTokens(gaugeControlSize: .large))
/// ```
///
/// The colours are tones, never colours, so the theme's checks cover them (``Theme/verify(overrides:)``). A complete
/// card says so in words with a checkmark, so it never shows by colour alone.
public struct CompletenessCardTokens: Sendable, Hashable {
    /// The tone of the ring while there's more to do. Nil: the accent.
    public var tone: Tone?
    /// The tone of the ring and the checkmark once it's complete. Nil: success.
    public var completeTone: Tone?
    /// The control size the ring is drawn at. Nil: regular.
    public var gaugeControlSize: ControlSize?
    /// The space between the ring and the words. Nil: the theme's medium space.
    public var spacing: CGFloat?

    /// Creates completeness card tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - tone: The tone of the ring while there's more to do.
    ///   - completeTone: The tone of the ring and the checkmark once it's complete.
    ///   - gaugeControlSize: The control size the ring is drawn at.
    ///   - spacing: The space between the ring and the words.
    public init(
        tone: Tone? = nil,
        completeTone: Tone? = nil,
        gaugeControlSize: ControlSize? = nil,
        spacing: CGFloat? = nil
    ) {
        self.tone = tone
        self.completeTone = completeTone
        self.gaugeControlSize = gaugeControlSize
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: CompletenessCardTokens) -> CompletenessCardTokens {
        CompletenessCardTokens(
            tone: overrides.tone ?? tone,
            completeTone: overrides.completeTone ?? completeTone,
            gaugeControlSize: overrides.gaugeControlSize ?? gaugeControlSize,
            spacing: overrides.spacing ?? spacing
        )
    }

    /// The tone the ring is drawn in, with more to do or complete.
    func resolvedTone(isComplete: Bool) -> Tone {
        isComplete ? completeTone ?? .success : tone ?? .accent
    }

    /// The control size the ring is drawn at.
    var resolvedGaugeControlSize: ControlSize {
        gaugeControlSize ?? .regular
    }

    /// The space between the ring and the words in `theme`.
    func spacing(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.spacing(spacing, in: theme, standard: theme.spacing.medium)
    }
}
