import SwiftUI

/// Values that change how the kit's filled track looks: how thick it is. ``RangeSlider``, ``ScaleIndicator``,
/// ``CapacityGaugeStyle`` and ``PageIndicator`` draw their tracks with them, so one value changes all four.
///
/// Every value is optional: nil keeps the kit's own. Unlike most components' lengths, the thickness is the same at
/// every density, a line's weight; it still grows with Dynamic Type, up to half as thick again.
///
/// ```swift
/// FilterSheet()
///     .componentTokens(\.filledTrack, FilledTrackTokens(thickness: 6))
/// ```
///
/// Whatever the value, the thickness never goes below 0, and a slider's thumb keeps its own size and takes touches
/// over at least ``HitArea/minimumSize``. The filled part's colour stays each component's own tone.
public struct FilledTrackTokens: Sendable, Hashable {
    /// How thick the track is at the default text size, in points, the same at every density. Nil: 4.
    public var thickness: CGFloat?

    /// Creates track tokens; each value left out keeps the kit's.
    ///
    /// - Parameter thickness: How thick the track is at the default text size, in points.
    public init(thickness: CGFloat? = nil) {
        self.thickness = thickness
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: FilledTrackTokens) -> FilledTrackTokens {
        FilledTrackTokens(thickness: overrides.thickness ?? thickness)
    }
}
