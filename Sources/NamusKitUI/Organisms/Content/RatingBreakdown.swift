import NamusKitCore
import SwiftUI

/// How something was rated, in full: its average and how many rated it, a bar for each star level, which filters the
/// ratings to it, and a button to write a review.
///
/// It draws the app's ``RatingSummary``: the average as a ``RatingIndicator``, then a ``HistogramRow`` for each level,
/// the highest first, filled to its share of the ratings. A tap on a bar filters to its stars, and a tap on the bar
/// filtered to clears the filter; the bar filtered to is selected. Before anyone has rated, it shows "No ratings yet"
/// and no bars. With `onWrite`, a "Write a review" button follows the bars. Topics people mention are the app's own
/// ``ChipGroup`` beside it.
///
/// ```swift
/// RatingBreakdown(product.ratings, selection: $starFilter) {
///     isWritingReview = true
/// }
/// ```
///
/// - States: rated or not yet; filtered to a level or not.
/// - Interactions: a tap on a bar filters to it or clears the filter; "Write a review" runs `onWrite`.
///
/// VoiceOver reads the average and the count, "Rated 4.3 out of 5, 1,204 ratings", then each bar as a button, "5 stars,
/// 812 ratings, 67 percent", selected while it filters, then "Write a review". The numbers are in the person's locale.
/// Its padding and the space between its parts come from ``RatingBreakdownTokens``.
///
/// It writes to the log under "ui.rating-breakdown": at info a person tapping "Write a review". Each bar writes its own
/// taps and selection under "ui.histogram-row", by its stars. Never a rating's words.
///
/// Don't use it for one rating beside a product's name: that's a ``RatingIndicator``. Don't use it to take a rating:
/// that's a ``RatingPicker``.
///
/// - Made of: a ``RatingIndicator``, a ``HistogramRow`` for each star level, and a `Button` in
///   ``SecondaryButtonStyle``, on the card `surface(_:)`.
/// - Used by: an app's product, place and seller reviews.
public struct RatingBreakdown: View {
    private let summary: RatingSummary
    private let selection: Binding<Int?>
    private let onWrite: (() -> Void)?

    /// Creates a breakdown of `summary`.
    ///
    /// - Parameters:
    ///   - summary: The ratings, as the app counts them.
    ///   - selection: The star level the ratings are filtered to; nil for none.
    ///   - onWrite: What "Write a review" does; nil, the default, for no button.
    public init(_ summary: RatingSummary, selection: Binding<Int?>, onWrite: (() -> Void)? = nil) {
        self.summary = summary
        self.selection = selection
        self.onWrite = onWrite
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The breakdown.
    public var body: some View {
        let tokens = theme.components.ratingBreakdown
        VStack(alignment: .leading, spacing: tokens.spacing(in: theme)) {
            RatingIndicator(summary)
            ForEach(RatingBreakdownLook.buckets(summary), id: \.self) { stars in
                HistogramRow(
                    Text(RatingBreakdownLook.starsWords(stars)),
                    fraction: summary.share(ofRating: stars),
                    count: summary.distribution[stars] ?? 0,
                    noun: RatingBreakdownLook.noun,
                    bucket: stars,
                    isSelected: selection.wrappedValue == stars
                ) {
                    RatingBreakdownLook.toggleFilter(stars, selection: selection)
                }
            }
            if let onWrite {
                Button {
                    RatingBreakdownLook.write(events: RatingBreakdownEvents(log: log), onWrite: onWrite)
                } label: {
                    Text(RatingBreakdownLook.writeWords)
                }
                .buttonStyle(.secondary)
            }
        }
        .padding(tokens.padding(in: theme))
        .surface(.card)
    }
}

/// What a rating breakdown shows, and what its taps do.
enum RatingBreakdownLook {
    /// "Write a review": the button after the bars.
    static var writeWords: LocalizedStringResource {
        LocalizedStringResource(
            "Write a review",
            bundle: #bundle,
            comment: "The button under how something was rated that starts writing a review of it."
        )
    }

    /// "5 stars": the words of the bar for a star level, in the form the number needs.
    static func starsWords(_ stars: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(stars) stars",
            bundle: #bundle,
            comment: "The words of one bar of how something was rated: the ratings of that many stars, such as 5 stars."
        )
    }

    /// What each bar's count is of: "812 ratings", as the rating indicator says it.
    static func noun(_ count: Int) -> Text {
        Text(RatingIndicatorLook.countWords(count))
    }

    /// The star levels a bar shows for, the highest first: none before anyone has rated.
    static func buckets(_ summary: RatingSummary) -> [Int] {
        summary.isEmpty ? [] : Array((1...max(summary.maximum, 1)).reversed())
    }

    /// What a tap on the bar for `stars` does: filters to it, or clears the filter where it's the one filtered to.
    static func toggleFilter(_ stars: Int, selection: Binding<Int?>) {
        selection.wrappedValue = selection.wrappedValue == stars ? nil : stars
    }

    /// What "Write a review" does: writes the tap, then runs `onWrite`.
    static func write(events: RatingBreakdownEvents, onWrite: () -> Void) {
        events.writeTapped()
        onWrite()
    }
}

/// What a rating breakdown writes to the log, under "ui.rating-breakdown": a person tapping "Write a review". Its bars
/// write their own taps.
struct RatingBreakdownEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.rating-breakdown"

    /// Events written to `log`, under the rating breakdown's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person tapped "Write a review".
    func writeTapped() {
        log.info("writeTapped")
    }
}

#Preview("Rating breakdown") {
    @Previewable @State var stars: Int?
    ThemesPreview {
        RatingBreakdown(
            RatingSummary(average: 4.3, count: 1_204, distribution: [5: 812, 4: 220, 3: 90, 2: 40, 1: 42]),
            selection: $stars
        ) {}
        .frame(width: 300)
    }
}
