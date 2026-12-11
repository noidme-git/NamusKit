import SwiftUI

/// Values that change how histogram rows look: the tone of their bars, the tone a selected row is drawn in, and the
/// space inside a row. ``HistogramRow`` draws with them.
///
/// Every value is optional: nil keeps the theme's own, worked out where the row is drawn. Lengths are in points at the
/// regular density, before the theme's density scales them.
///
/// ```swift
/// RatingBreakdown()
///     .componentTokens(\.histogramRow, HistogramRowTokens(tone: .warning))
/// ```
///
/// Colours are tones, never colours, so the theme's checks cover them (``Theme/verify(overrides:)``).
public struct HistogramRowTokens: Sendable, Hashable {
    /// The tone a row's bar fills in. Nil: the accent.
    public var tone: Tone?
    /// The tone a selected row's surface is drawn in. Nil: the accent.
    public var selectedTone: Tone?
    /// The space between a row's edge and its words and bar, seen while it's selected. Nil: the theme's extra-small
    /// space.
    public var padding: CGFloat?

    /// Creates histogram row tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - tone: The tone a row's bar fills in.
    ///   - selectedTone: The tone a selected row's surface is drawn in.
    ///   - padding: The space between a row's edge and its words and bar.
    public init(tone: Tone? = nil, selectedTone: Tone? = nil, padding: CGFloat? = nil) {
        self.tone = tone
        self.selectedTone = selectedTone
        self.padding = padding
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: HistogramRowTokens) -> HistogramRowTokens {
        HistogramRowTokens(
            tone: overrides.tone ?? tone,
            selectedTone: overrides.selectedTone ?? selectedTone,
            padding: overrides.padding ?? padding
        )
    }
}
