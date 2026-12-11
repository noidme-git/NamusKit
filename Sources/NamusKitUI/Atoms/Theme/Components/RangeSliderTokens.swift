import SwiftUI

/// Values that change how range sliders look: the tone of their filled track, whether they show their values above
/// the track, and the space between the values and the track. ``RangeSlider`` draws with them.
///
/// Every value is optional: nil keeps the theme's own, worked out where the slider is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them. Whatever the values, its thumbs take touches over at
/// least ``HitArea/minimumSize``.
///
/// ```swift
/// FilterSheet()
///     .componentTokens(\.rangeSlider, RangeSliderTokens(showsValues: false))
/// ```
///
/// The track's colour is a tone, never a colour, so the theme's checks cover it (``Theme/verify(overrides:)``).
public struct RangeSliderTokens: Sendable, Hashable {
    /// The tone of the filled part of the track. Nil: the accent.
    public var tone: Tone?
    /// Whether the values show above the track, such as "₹1,000 – ₹5,000". Nil: they show.
    public var showsValues: Bool?
    /// The space between the values and the track. Nil: the theme's small space.
    public var spacing: CGFloat?

    /// Creates range slider tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - tone: The tone of the filled part of the track.
    ///   - showsValues: Whether the values show above the track.
    ///   - spacing: The space between the values and the track.
    public init(tone: Tone? = nil, showsValues: Bool? = nil, spacing: CGFloat? = nil) {
        self.tone = tone
        self.showsValues = showsValues
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: RangeSliderTokens) -> RangeSliderTokens {
        RangeSliderTokens(
            tone: overrides.tone ?? tone,
            showsValues: overrides.showsValues ?? showsValues,
            spacing: overrides.spacing ?? spacing
        )
    }
}
