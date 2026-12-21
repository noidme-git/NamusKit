import SwiftUI

/// Values that change how far a celebration overlay's sparkle grows as it bursts. ``CelebrationOverlay`` draws with
/// them, where the app asks for the sparkle.
///
/// Every value is optional: nil, or a value that isn't a scale above 0, keeps the theme's own. Each is a scale of what
/// the sparkle is behind: the faces, or the words where there are none.
///
/// ```swift
/// MatchScreen()
///     .componentTokens(\.celebrationOverlay, CelebrationOverlayTokens(sparkleEndScale: 2.2))
/// ```
public struct CelebrationOverlayTokens: Sendable, Hashable {
    /// How large the sparkle is as it shows, against what it's behind. Nil: a little larger, 1.2, so it shows around
    /// the faces.
    public var sparkleStartScale: CGFloat?
    /// How large it is once it has burst, as it fades out. Nil: 1.8.
    public var sparkleEndScale: CGFloat?

    /// Creates celebration overlay tokens; a value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - sparkleStartScale: How large the sparkle is as it shows, against what it's behind.
    ///   - sparkleEndScale: How large it is once it has burst.
    public init(sparkleStartScale: CGFloat? = nil, sparkleEndScale: CGFloat? = nil) {
        self.sparkleStartScale = sparkleStartScale
        self.sparkleEndScale = sparkleEndScale
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: CelebrationOverlayTokens) -> CelebrationOverlayTokens {
        CelebrationOverlayTokens(
            sparkleStartScale: overrides.sparkleStartScale ?? sparkleStartScale,
            sparkleEndScale: overrides.sparkleEndScale ?? sparkleEndScale
        )
    }
}
