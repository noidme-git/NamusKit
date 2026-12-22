import SwiftUI

/// How the rating indicators in a part of an app draw: as their own style asks, or as a pill in the tone of the
/// rating's band.
///
/// The pill draws the average with one decimal and a filled symbol beside it, "4.3 ★", in a badge's shape and
/// padding, filled in the tone the app gives, and its number and symbol in the colour that reads on that fill. The app
/// decides the tone by its own bands, such as success from 4 and warning below 3; the number says the rating, so the
/// colour is never all that does. It grows with the text, wrapping at the accessibility sizes as a badge does, and the
/// symbol sits after the number, so it mirrors in right-to-left languages. VoiceOver reads it as one element, "Rated
/// 4.3 out of 5", as it shows it, with no count, which it doesn't show. Before anyone has rated it, it shows nothing
/// and VoiceOver hears nothing of it: a pill of nothing would say nothing. It writes nothing to the log.
///
/// ```swift
/// RatingIndicator(product.rating)
///     .ratingIndicatorStyle(.pill(tone: product.rating.average >= 4 ? .success : .warning))
/// ```
///
/// Set it on each card or row, in the tone of that rating's band, as above: every rating indicator inside draws as a
/// pill in that one tone, so a tone set once over a list would colour a poor rating as a good one.
///
/// - Made of: the average in a text role and an ``Icon``, drawn as a ``Badge`` is.
/// - Used by: an app's product and seller cards.
public struct RatingIndicatorStyle: Sendable, Hashable {
    /// The tone of the pill's fill, or nil for the indicator's own style.
    let pillTone: Tone?

    /// Each indicator draws in the style it was created with. The default.
    public static let automatic = RatingIndicatorStyle(pillTone: nil)

    /// A pill, "4.3 ★", filled in `tone`: the tone of the rating's band, which the app decides.
    public static func pill(tone: Tone) -> RatingIndicatorStyle {
        RatingIndicatorStyle(pillTone: tone)
    }
}

extension View {
    /// Sets how the rating indicators in this view draw: in their own style, the default, or as a pill in the tone of
    /// the rating's band. Set a pill on each card or row whose rating it colours, since its tone holds for every
    /// indicator inside.
    ///
    /// ```swift
    /// ProductCard(product)
    ///     .ratingIndicatorStyle(.pill(tone: .success))
    /// ```
    ///
    /// - Made of: the setting the rating indicators under it read.
    /// - Used by: an app's cards and rows that show ratings as pills.
    public func ratingIndicatorStyle(_ style: RatingIndicatorStyle) -> some View {
        environment(\.ratingIndicatorStyle, style)
    }
}

extension EnvironmentValues {
    /// How the rating indicators in a view draw.
    @Entry var ratingIndicatorStyle = RatingIndicatorStyle.automatic
}

/// A rating drawn as a pill, "4.3 ★", in `tone`; nothing before anyone has rated it.
struct RatingPill: View {
    let summary: RatingSummary
    let tone: Tone

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        if !summary.isEmpty {
            let metrics = RatingIndicatorMetrics(theme.components.ratingIndicator, in: theme)
            HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xxSmall) {
                Text(summary.average, format: RatingIndicatorLook.averageStyle)
                    .monospacedDigit()
                Icon(systemImage: metrics.systemImage, coloring: .inherited)
                    .symbolVariant(.fill)
            }
            .badgeChrome(tone: tone)
            .viewAccessibility(RatingIndicatorLook.pillAccessibility(summary))
        }
    }
}

extension RatingIndicatorLook {
    /// What VoiceOver hears of a rating drawn as a pill: one element, "Rated 4.3 out of 5", as it shows; nothing
    /// before anyone has rated it, when it shows nothing.
    static func pillAccessibility(_ summary: RatingSummary) -> ViewAccessibility {
        summary.isEmpty ? .hidden : .reading(rated(summary))
    }
}

#Preview("Rating pill") {
    ThemesPreview {
        HStack(spacing: 12) {
            RatingIndicator(RatingSummary(average: 4.3, count: 1_204))
                .ratingIndicatorStyle(.pill(tone: .success))
            RatingIndicator(RatingSummary(average: 3.1, count: 40))
                .ratingIndicatorStyle(.pill(tone: .accent))
            RatingIndicator(RatingSummary(average: 2.4, count: 9))
                .ratingIndicatorStyle(.pill(tone: .warning))
        }
    }
}
