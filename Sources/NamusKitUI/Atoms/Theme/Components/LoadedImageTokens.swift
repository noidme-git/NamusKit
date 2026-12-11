import SwiftUI

/// Values that change how loaded images look: whether they're clipped to the theme's card corners, and how much a
/// preview is blurred while the full image loads. ``LoadedImage`` draws with them.
///
/// Every value is optional: nil keeps the theme's own, worked out where the image is drawn.
///
/// ```swift
/// Gallery()
///     .componentTokens(\.loadedImage, LoadedImageTokens(isClipped: false))
/// ```
public struct LoadedImageTokens: Sendable, Hashable {
    /// Whether the image, its placeholder and its preview are clipped to the theme's card shape. Nil: they are.
    public var isClipped: Bool?
    /// How far a preview is blurred, in points, while the full image loads. Nil: the blur hidden content takes
    /// (``SwiftUI/View/concealed(_:label:)``), an eighth of the image's longer side. A hidden image's preview always
    /// takes that blur, under the lock, whatever this says.
    public var previewBlurRadius: CGFloat?

    /// Creates loaded image tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - isClipped: Whether the image is clipped to the theme's card shape.
    ///   - previewBlurRadius: How far a preview is blurred, in points.
    public init(isClipped: Bool? = nil, previewBlurRadius: CGFloat? = nil) {
        self.isClipped = isClipped
        self.previewBlurRadius = previewBlurRadius
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: LoadedImageTokens) -> LoadedImageTokens {
        LoadedImageTokens(
            isClipped: overrides.isClipped ?? isClipped,
            previewBlurRadius: overrides.previewBlurRadius ?? previewBlurRadius
        )
    }
}
