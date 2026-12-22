import SwiftUI

extension View {
    /// Lays a dark gradient behind this view's words and symbols where they sit over a photo or a video, so they
    /// read on any picture, and draws them in white, as clear glass draws what's on it.
    ///
    /// The scrim is at its strongest from `edge` across the whole view: dark enough there for white text to read at
    /// WCAG AA (4.5:1) on the brightest picture, or AAA (7:1) where the theme's text does: with Increase Contrast,
    /// or in a theme made for it, such as ``Theme/highContrast``. Past the view's other side it
    /// fades out over the theme's extra-large spacing, so it has no hard line. A theme whose surface over media dims
    /// what's behind it more (``GlassSurface/dimmed(_:)`` on its ``SurfaceRole/overlayOnMedia`` surface) darkens the
    /// scrim to match. Content that sets its own colour keeps it.
    ///
    /// Apply it to the words, laid along the picture's edge at its full width, not to the picture:
    ///
    /// ```swift
    /// photo
    ///     .overlay(alignment: .bottom) {
    ///         VStack(alignment: .leading) {
    ///             Text(name).textStyle(.title2)
    ///             Text(city)
    ///         }
    ///         .padding(theme.spacing.large)
    ///         .frame(maxWidth: .infinity, alignment: .leading)
    ///         .legibilityScrim(edge: .bottom)
    ///     }
    ///     .clipShape(.rect(cornerRadius: theme.corners.large))
    /// ```
    ///
    /// The scrim is decoration: it takes no taps, and VoiceOver reads only the words. It writes nothing to the log.
    ///
    /// Don't apply it to the picture, or under words already on a surface over media, which reads on any picture by
    /// itself.
    ///
    /// - Made of: a gradient behind the view, dark enough for white text at the theme's text contrast.
    /// - Used by: ``CallControls``, ``ParticipantTile``, ``ProfileTile``; the templates' full-bleed stage, which
    ///   ``CallTemplate``, ``CameraTemplate``, ``DiscoveryTemplate``, ``LiveStreamTemplate`` and ``MediaSendTemplate``
    ///   are drawn on, under its chrome where it lies over media, as over a call's video or a photo about to be sent;
    ///   ``PagedFeedTemplate``, under the app's words at each page's foot; and an app's words over photos.
    ///
    /// - Parameter edge: The picture's edge the words sit along, where the scrim is darkest.
    public func legibilityScrim(edge: VerticalEdge) -> some View {
        modifier(LegibilityScrimModifier(edge: edge))
    }
}

/// The words in white, on the scrim.
private struct LegibilityScrimModifier: ViewModifier {
    let edge: VerticalEdge

    @Environment(\.resolvedTheme) private var theme

    func body(content: Content) -> some View {
        content
            .foregroundStyle(.white)
            .background {
                LegibilityScrim(
                    edge: edge,
                    opacity: LegibilityScrimLook.opacity(in: theme),
                    fade: theme.spacing.xxLarge
                )
            }
    }
}

/// Black at `opacity` behind the view, from `edge` to its other side, then fading to nothing over `fade` points
/// beyond it.
private struct LegibilityScrim: View {
    let edge: VerticalEdge
    let opacity: Double
    let fade: CGFloat

    var body: some View {
        let band = Color.black.opacity(opacity)
        let ramp = LinearGradient(
            colors: [Color.black.opacity(opacity), Color.black.opacity(0)],
            startPoint: edge == .bottom ? .bottom : .top,
            endPoint: edge == .bottom ? .top : .bottom
        )
        .frame(height: fade)
        VStack(spacing: 0) {
            if edge == .bottom {
                ramp
                band
            } else {
                band
                ramp
            }
        }
        .padding(edge == .bottom ? .top : .bottom, -fade)
        .allowsHitTesting(false)
        .viewAccessibility(LegibilityScrimLook.accessibility)
    }
}

/// How dark a legibility scrim is, worked out from the contrast white text needs on the brightest picture, and what
/// VoiceOver hears of it.
enum LegibilityScrimLook {
    /// What VoiceOver hears of the scrim: nothing, since it's decoration; the words on it are read as they are.
    static let accessibility = ViewAccessibility.hidden

    /// How finely the opacity is searched: whole percents.
    static let opacityStep = 0.01

    /// The opacity of black at the scrim's strongest in `theme`: enough for white text to reach the contrast the
    /// theme's text reads at there on a white picture, or the dimming the theme gives its surface over media,
    /// whichever is more.
    static func opacity(in theme: ResolvedTheme) -> Double {
        let readable = theme.textContrast >= .enhancedText ? enhancedOpacity : standardOpacity
        return max(readable, overlayDimming(of: theme.material(for: .overlayOnMedia)))
    }

    /// The least opacity for white text to read at AA, 4.5:1, on white.
    static let standardOpacity = minimumOpacity(reaching: .text)

    /// The least opacity for white text to read at AAA, 7:1, on white: the scrim where the theme's text reads at it.
    static let enhancedOpacity = minimumOpacity(reaching: .enhancedText)

    /// The least opacity of black, in whole percents, over a white picture under which white text reaches
    /// `requirement`, with the palettes' margin; 1 if none does.
    static func minimumOpacity(reaching requirement: ContrastRequirement) -> Double {
        let target = requirement.minimumRatio + PaletteGenerator.margin
        let steps = Int((1 / opacityStep).rounded())
        for step in 0...steps {
            let opacity = Double(step) * opacityStep
            if SRGBColor.white.contrastRatio(with: backdrop(opacity: opacity)) >= target {
                return opacity
            }
        }
        return 1
    }

    /// A white picture under black at `opacity`: what the scrim leaves of the brightest picture.
    static func backdrop(opacity: Double) -> SRGBColor {
        SRGBColor.black.composited(over: .white, opacity: opacity)
    }

    /// How much a theme's surface over media dims what's behind it, as the theme made it: a glass surface's dimming,
    /// and none for any other material.
    static func overlayDimming(of material: Theme.SurfaceMaterial) -> Double {
        guard case .glass(let glass) = material else { return 0 }
        return glass.dimming
    }
}

#Preview("Legibility scrim") {
    ThemesPreview {
        LegibilityScrimPreview(edge: .bottom)
        LegibilityScrimPreview(edge: .top)
    }
}

/// A stand-in photo, white at the top as the brightest pictures are, with words along `edge` on the scrim.
private struct LegibilityScrimPreview: View {
    let edge: VerticalEdge

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        LinearGradient(
            colors: [.white, theme.palette.warning.fill, theme.palette.accent.fill],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(width: 140, height: 140)
        .overlay(alignment: edge == .bottom ? .bottom : .top) {
            VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
                Text(verbatim: "Ada, 29").textStyle(.headline)
                Text(verbatim: "London").textStyle(.footnote)
            }
            .padding(theme.spacing.medium)
            .frame(maxWidth: .infinity, alignment: .leading)
            .legibilityScrim(edge: edge)
        }
        .clipShape(theme.corners.shape(for: .card))
    }
}
