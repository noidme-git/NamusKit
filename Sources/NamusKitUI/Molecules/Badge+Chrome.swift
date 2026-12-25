import SwiftUI

extension View {
    /// Draws this view as a badge is drawn: its words in the caption style, in the tone's colour for content on its
    /// fill, padded on that fill in the theme's small-control shape, at least the badge tokens' least side
    /// (``BadgeTokens/minimumSide``), and wrapping at the accessibility text sizes. Muted, it's drawn in neutral
    /// colours, as where `badgeProminence` is decreased.
    ///
    /// ``Badge`` draws through it, and so does a mark drawn as a badge with more than a badge holds, such as
    /// ``RatingIndicator``'s pill, a number and a symbol: one look for every badge.
    func badgeChrome(tone: Tone, isMuted: Bool = false) -> some View {
        modifier(BadgeChrome(tone: tone, isMuted: isMuted))
    }
}

/// What ``SwiftUI/View/badgeChrome(tone:isMuted:)`` draws around a badge's content.
private struct BadgeChrome: ViewModifier {
    let tone: Tone
    let isMuted: Bool

    @Environment(\.resolvedTheme) private var theme
    @TextScale(relativeTo: .caption) private var textScale
    @TypeScale(relativeTo: .caption) private var typeScale

    func body(content: Content) -> some View {
        let palette = theme.palette
        let minimumSide = BadgeMetrics.minimumSide(theme.components.badge, density: theme.density, textScale: textScale)
        content
            .textLook(.markLabel)
            .lineLimit(theme.labelLineLimit)
            .foregroundStyle(isMuted ? palette.secondaryText : palette[tone].onFill)
            .padding(.horizontal, theme.spacing.xSmall + theme.spacing.xxSmall)
            .padding(
                .vertical,
                BadgeMetrics.verticalPadding(
                    stacksContent: theme.stacksContent,
                    spacing: theme.spacing,
                    typeScale: typeScale
                )
            )
            .frame(minWidth: minimumSide, minHeight: minimumSide)
            .background(isMuted ? palette.fill : palette[tone].fill, in: theme.corners.smallControl)
    }
}
