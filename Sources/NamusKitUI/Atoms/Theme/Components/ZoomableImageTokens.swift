import SwiftUI

/// Values that change how far zoomable images magnify. ``ZoomableImage`` zooms with them; the picture takes its look
/// from ``LoadedImageTokens``, unclipped.
///
/// Every value is optional: nil keeps the kit's own. A most magnification below fitting the frame keeps it fitting.
///
/// ```swift
/// ProductPhotos()
///     .componentTokens(\.zoomableImage, ZoomableImageTokens(maximumScale: 3))
/// ```
public struct ZoomableImageTokens: Sendable, Hashable {
    /// The most a picture magnifies, as a multiple of its size fitting the frame. Nil: four times.
    public var maximumScale: Double?

    /// Creates zoomable image tokens; a value left out keeps the kit's.
    ///
    /// - Parameter maximumScale: The most a picture magnifies, as a multiple of its size fitting the frame.
    public init(maximumScale: Double? = nil) {
        self.maximumScale = maximumScale
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: ZoomableImageTokens) -> ZoomableImageTokens {
        ZoomableImageTokens(maximumScale: overrides.maximumScale ?? maximumScale)
    }

    /// The most a picture magnifies: four times where it isn't a number, and never below fitting.
    var resolvedMaximumScale: CGFloat {
        guard let maximumScale, maximumScale.isFinite else { return 4 }
        return max(CGFloat(maximumScale), 1)
    }
}
