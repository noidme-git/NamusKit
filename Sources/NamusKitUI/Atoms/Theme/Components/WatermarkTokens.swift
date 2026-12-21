import SwiftUI

/// Values that change how watermarks look: how opaque their text is, and how far the dark edge around it blurs.
/// ``SwiftUI/View/watermark(_:)`` draws with them.
///
/// Every value is optional: nil keeps the kit's own. Unlike most components' lengths, the edge's blur is the same at
/// every density and text size, as the mark's own type sets its size.
///
/// ```swift
/// PhotoViewer()
///     .componentTokens(\.watermark, WatermarkTokens(opacity: 0.3))
/// ```
///
/// Whatever the values, the opacity stays from 0 to 1 and the blur never goes below 0. A mark people can't see
/// through hides the photo under it, so keep it faint.
public struct WatermarkTokens: Sendable, Hashable {
    /// How opaque the mark is, from 0 (not drawn) to 1 (solid). Nil: 0.22, faint enough to see the photo through.
    public var opacity: Double?
    /// How far the dark edge around the light text blurs, in points, the same at every density and text size. Nil: 1.
    public var edgeBlur: CGFloat?

    /// Creates watermark tokens; each value left out keeps the kit's.
    ///
    /// - Parameters:
    ///   - opacity: How opaque the mark is, from 0 to 1.
    ///   - edgeBlur: How far the dark edge around the text blurs, in points.
    public init(opacity: Double? = nil, edgeBlur: CGFloat? = nil) {
        self.opacity = opacity
        self.edgeBlur = edgeBlur
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: WatermarkTokens) -> WatermarkTokens {
        WatermarkTokens(
            opacity: overrides.opacity ?? opacity,
            edgeBlur: overrides.edgeBlur ?? edgeBlur
        )
    }
}
