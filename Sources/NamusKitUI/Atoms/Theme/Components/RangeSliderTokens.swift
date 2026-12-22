import SwiftUI

/// Values that change how range sliders look: the tone of their filled track, whether they show their values above
/// the track, the space between the values and the track, and how much a thumb grows while it's dragged.
/// ``RangeSlider`` draws with them.
///
/// Every value is optional: nil keeps the theme's own, worked out where the slider is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them; the dragging scale is a scale of the thumb's own size,
/// which the density doesn't change. Whatever the values, its thumbs take touches over at least
/// ``HitArea/minimumSize``, and a dragged thumb grows only where the theme's motion settles pressed controls and its
/// surface isn't Liquid Glass, which answers the touch itself. The track's thickness is the track's own
/// (``FilledTrackTokens``).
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
    /// How large a thumb grows while it's dragged, as a scale of its size: 1.3 grows it by almost a third, and 1
    /// doesn't grow it. Nil: 1.15. A scale below 1 never shrinks it.
    public var draggingScale: CGFloat?

    /// Creates range slider tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - tone: The tone of the filled part of the track.
    ///   - showsValues: Whether the values show above the track.
    ///   - spacing: The space between the values and the track.
    ///   - draggingScale: How large a thumb grows while it's dragged, as a scale of its size.
    public init(
        tone: Tone? = nil,
        showsValues: Bool? = nil,
        spacing: CGFloat? = nil,
        draggingScale: CGFloat? = nil
    ) {
        self.tone = tone
        self.showsValues = showsValues
        self.spacing = spacing
        self.draggingScale = draggingScale
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: RangeSliderTokens) -> RangeSliderTokens {
        RangeSliderTokens(
            tone: overrides.tone ?? tone,
            showsValues: overrides.showsValues ?? showsValues,
            spacing: overrides.spacing ?? spacing,
            draggingScale: overrides.draggingScale ?? draggingScale
        )
    }
}
