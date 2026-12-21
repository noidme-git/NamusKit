import SwiftUI

/// The short sparkle a celebration bursts with as it shows, behind its faces, or its words where it has none: the
/// sparkles symbol, fitted to what it's behind, in the colour of the surface under it, which grows outward and fades,
/// once, as the theme's emphasized change, gone in under a second, as far as ``CelebrationOverlayTokens`` say. The
/// overlay draws it only where the app asks and motion isn't reduced; VoiceOver never hears it.
struct CelebrationSparkle: View {
    @Environment(\.resolvedTheme) private var theme
    @State private var hasBurst = false

    var body: some View {
        Icon(systemImage: CelebrationOverlayLook.sparkleSymbol, coloring: .inherited, sizing: .fitted)
            .scaleEffect(
                CelebrationOverlayLook.sparkleScale(hasBurst: hasBurst, tokens: theme.components.celebrationOverlay)
            )
            .opacity(CelebrationOverlayLook.sparkleOpacity(hasBurst: hasBurst))
            .allowsHitTesting(false)
            .viewAccessibility(CelebrationOverlayLook.sparkleAccessibility)
            .onAppear {
                withAnimation(CelebrationOverlayLook.sparkleAnimation(theme.motion)) {
                    hasBurst = true
                }
            }
    }
}

extension CelebrationOverlayLook {
    /// The symbol that bursts behind the faces.
    static let sparkleSymbol = "sparkles"

    /// Whether the sparkle the app asked for, where `sparkles`, plays in `motion`: never where motion is reduced, as
    /// with Reduce Motion, which every theme's motion gives way to, where the words fade in alone.
    static func playsSparkle(_ sparkles: Bool, motion: Theme.MotionStyle) -> Bool {
        sparkles && !motion.fadesTransitions
    }

    /// How the sparkle bursts in `motion`: once, as the theme's emphasized change, which settles in under a second in
    /// every theme.
    static func sparkleAnimation(_ motion: Theme.MotionStyle) -> Animation {
        motion.animation(.emphasized)
    }

    /// How large the sparkle is against what it's behind, as `tokens` say: a little larger as it starts, so it shows
    /// around the faces, 1.2 unless the theme says otherwise, and larger still once it has burst, 1.8.
    static func sparkleScale(hasBurst: Bool, tokens: CelebrationOverlayTokens) -> CGFloat {
        let scale = hasBurst ? tokens.sparkleEndScale : tokens.sparkleStartScale
        guard let scale, scale.isFinite, scale > 0 else {
            return hasBurst ? standardSparkleScales.end : standardSparkleScales.start
        }
        return scale
    }

    /// The sparkle's scales where the theme sets none: 1.2 as it shows, 1.8 once it has burst.
    static let standardSparkleScales = (start: CGFloat(1.2), end: CGFloat(1.8))

    /// How strongly the sparkle shows: fully as it starts, and not at all once it has burst, so it plays once.
    static func sparkleOpacity(hasBurst: Bool) -> Double {
        hasBurst ? 0 : 1
    }

    /// What VoiceOver hears of the sparkle: nothing, as the words say what happened, once.
    static let sparkleAccessibility = ViewAccessibility.hidden
}
