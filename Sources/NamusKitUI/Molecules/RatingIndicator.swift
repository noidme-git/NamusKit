import SwiftUI

/// What people rated something, for reading, not for rating: symbols filled to the average, the average itself, and
/// how many rated it.
///
/// The full style draws a symbol for each step of the scale, filled to the average (4.3 fills four and a third of the
/// fifth), then the average with one decimal and the count in parentheses, in its short form: "4.3 (1.2K)". The compact
/// style draws one full symbol before the average and the count, for a dense row or a card. The symbols style draws
/// the symbols alone, for one person's rating, as on a review. At the accessibility text sizes the average and the
/// count move under the symbols. Wherever the symbols stand alone on their line, in the symbols style and at those
/// sizes, they wrap onto the next line where they run out of room, as a ten-step scale's do on a phone; beside the
/// numbers they keep to one line, on the numbers' baseline. Before anyone has rated it, it says "No ratings yet",
/// rather than an average of nothing. The numbers are written as the locale writes them, inside room it keeps for the
/// marks the locale's digits and words draw past their lines, and the symbols fill from the leading edge, so they
/// mirror in right-to-left languages.
///
/// ```swift
/// RatingIndicator(product.rating)
/// RatingIndicator(seller.rating, style: .compact)
/// RatingIndicator(RatingSummary(average: Double(review.stars), count: 1), style: .symbols)
/// ```
///
/// VoiceOver reads it as one element: "Rated 4.3 out of 5", then "1,204 ratings" as its value, in a form for one and a
/// form for several in each language the kit ships; never the short form, and nothing of the symbols. The symbols
/// style, which shows no numbers, reads only the rating, as a whole number where it is one: "Rated 4 out of 5". Its
/// symbol, the symbol's tone and its spacing come from ``RatingIndicatorTokens`` and the theme.
///
/// It only draws, and writes nothing to the log: the app writes the change that sets it.
///
/// `ratingIndicatorStyle(.pill(tone:))`, set on a card or a row, draws its indicators as a pill, "4.3 ★", filled in
/// the tone of the rating's band, which the app gives: see ``RatingIndicatorStyle``.
///
/// Don't use it to ask for a rating: that's a control people rate with, which takes the taps and names each choice.
/// Don't use it for a share or a score that isn't a rating, such as a profile's completeness: that's a gauge.
///
/// - Made of: ``RatingSymbol``s, wrapped as a ``FlowStack`` wraps where they stand alone, the average in a text role,
///   and a ``CountText``, inside a ``TextMarkRoom``; as a pill, the average and an ``Icon`` drawn as a ``Badge`` is.
/// - Used by: ``FacetSection``, ``ListingRow``, ``ProductCard``, ``RatingBreakdown``, ``ReviewRow``, and an app's
///   product cards and pages, seller and review summaries,
///   and ``ProviderCard``'s rating.
public struct RatingIndicator: View {
    /// How much of a rating the indicator draws.
    public enum Style: Sendable, Hashable, CaseIterable {
        /// A symbol for each step of the scale, filled to the average, then the average and the count.
        case full
        /// One symbol, then the average and the count: for a dense row or a card.
        case compact
        /// A symbol for each step of the scale, filled to the rating, and no numbers: one person's rating, as on a
        /// review.
        case symbols
    }

    private let summary: RatingSummary
    private let style: Style

    /// Creates a rating indicator.
    ///
    /// - Parameters:
    ///   - summary: The average, the count and the scale, as the app has them.
    ///   - style: How much of it to draw: every symbol, or one; every symbol by default.
    public init(_ summary: RatingSummary, style: Style = .full) {
        self.summary = summary
        self.style = style
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.ratingIndicatorStyle) private var indicatorStyle

    /// The rating.
    public var body: some View {
        if let tone = indicatorStyle.pillTone {
            RatingPill(summary: summary, tone: tone)
        } else {
            drawn
        }
    }

    /// The rating in its own style.
    @ViewBuilder private var drawn: some View {
        let metrics = RatingIndicatorMetrics(theme.components.ratingIndicator, in: theme)
        let fills = RatingIndicatorLook.fills(summary, style: style)
        Group {
            if summary.isEmpty {
                Self.noRatings
                    .textRole(.secondary)
            } else {
                // Side by side, on the numbers' baseline; at the accessibility sizes the average and the count move
                // under the symbols. Alone on their line, the symbols wrap where they run out of room.
                let layout = theme.sideBySideLayout(
                    alignment: .firstTextBaseline,
                    spacing: metrics.spacing,
                    stackedSpacing: theme.spacing.xxSmall
                )
                let symbolSpacing = theme.spacing.xxSmall
                let symbolsLayout = RatingIndicatorLook.symbolsWrap(style, stacksContent: theme.stacksContent)
                    ? AnyLayout(FlowLayout(alignment: .leading, spacing: symbolSpacing, lineSpacing: symbolSpacing))
                    : AnyLayout(HStackLayout(spacing: symbolSpacing))
                layout {
                    symbolsLayout {
                        ForEach(fills.indices, id: \.self) { index in
                            RatingSymbol(
                                fill: fills[index],
                                systemImage: metrics.systemImage,
                                tone: metrics.symbolTone
                            )
                        }
                    }
                    if style != .symbols {
                        HStack(alignment: .firstTextBaseline, spacing: metrics.spacing) {
                            Text(summary.average, format: RatingIndicatorLook.averageStyle)
                                .monospacedDigit()
                                .textRole(.emphasis)
                            CountText(summary.count, notation: .compact, isParenthesized: true)
                                .textRole(.secondary)
                        }
                    }
                }
                .lineLimit(theme.labelLineLimit)
            }
        }
        .textMarkRoom()
        .viewAccessibility(RatingIndicatorLook.accessibility(summary, style: style))
    }

    /// "No ratings yet": what shows, and what VoiceOver reads, before anyone has rated it.
    static var noRatings: Text {
        Text(RatingIndicatorLook.noRatingsWords)
    }
}

/// What a rating indicator draws and what VoiceOver hears of it, from its summary.
enum RatingIndicatorLook {
    /// How the average is written: one decimal, as the locale writes numbers, "4.3".
    static let averageStyle = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(1))

    /// How a rating is read where no number shows: as a whole number where it is one, "4", else with one decimal,
    /// "4.5".
    static let spokenRatingStyle = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...1))

    /// Whether the symbols wrap onto the next line where they run out of room: wherever they stand alone on their
    /// line, in the symbols style and where the numbers move under them (`stacksContent`), so a ten-step scale fits a
    /// phone at the accessibility sizes. Beside the numbers they keep to one line, on the numbers' baseline.
    static func symbolsWrap(_ style: RatingIndicator.Style, stacksContent: Bool) -> Bool {
        style == .symbols || stacksContent
    }

    /// The fill of each symbol: one for each step of the scale, filled to the average, in the full and the symbols
    /// styles; one full symbol in the compact style.
    static func fills(_ summary: RatingSummary, style: RatingIndicator.Style) -> [Double] {
        switch style {
        case .compact:
            [1]
        case .full, .symbols:
            (1...summary.maximum).map { RatingFill(position: $0, rating: summary.average).share }
        }
    }

    /// What VoiceOver hears of a rating drawn in `style`: one element, "Rated 4.3 out of 5", with "1,204 ratings" as
    /// its value; in the symbols style, which shows no numbers, the rating alone, "Rated 4 out of 5"; or "No ratings
    /// yet" before anyone has rated it.
    static func accessibility(_ summary: RatingSummary, style: RatingIndicator.Style = .full) -> ViewAccessibility {
        guard !summary.isEmpty else { return .reading(.kit(noRatingsWords)) }
        guard style != .symbols else { return .reading(rated(summary, format: spokenRatingStyle)) }
        return .reading(rated(summary), value: .kit(countWords(summary.count)))
    }

    /// "Rated 4.3 out of 5", the average written in `format`.
    static func rated(
        _ summary: RatingSummary,
        format: FloatingPointFormatStyle<Double> = averageStyle
    ) -> ViewAccessibility.Words {
        .kit(LocalizedStringResource(
            "Rated \(summary.average, format: format) out of \(summary.maximum, format: .number)",
            bundle: #bundle,
            comment: "VoiceOver's reading of a rating: its average, then the highest on the scale: Rated 4.3 out of 5."
        ))
    }

    /// "1,204 ratings": how many rated it, in the form the count needs.
    static func countWords(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(count) ratings",
            bundle: #bundle,
            comment: "VoiceOver's reading of how many people rated something, after its average: 1,204 ratings."
        )
    }

    /// "No ratings yet".
    static var noRatingsWords: LocalizedStringResource {
        LocalizedStringResource(
            "No ratings yet",
            bundle: #bundle,
            comment: "Shown, and read by VoiceOver, in place of a rating before anyone has rated something."
        )
    }
}

/// A rating indicator's symbol, its tone and its spacing where it's drawn: its tokens over the theme's.
struct RatingIndicatorMetrics: Hashable {
    /// The symbol each rating is drawn with.
    let systemImage: String
    /// The tone of each symbol's filled part.
    let symbolTone: Tone
    /// The space between the symbols, the average and the count.
    let spacing: CGFloat

    /// The metrics of a rating indicator with `tokens` in `theme`.
    init(_ tokens: RatingIndicatorTokens, in theme: ResolvedTheme) {
        systemImage = tokens.systemImage ?? "star"
        symbolTone = tokens.symbolTone ?? .warning
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.xSmall)
    }
}

#Preview("Rating indicator") {
    ThemesPreview {
        VStack(alignment: .leading, spacing: 12) {
            RatingIndicator(RatingSummary(average: 4.3, count: 1_204))
            RatingIndicator(RatingSummary(average: 3.5, count: 12), style: .compact)
            RatingIndicator(RatingSummary(average: 0, count: 0))
        }
    }
}
