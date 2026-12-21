import SwiftUI

/// The states a product's reviews are shown in: every review, the most helpful first; the four-star reviews; those
/// that mention washing, the lowest rated first; filters that match nothing; no reviews yet; loading; and a load that
/// failed.
enum ReviewsState: PageState {
    case reviews
    case filtered
    case topic
    case noMatches
    case none
    case loading
    case failed

    static let gallery = ReviewsState.reviews
}

/// The orders reviews can be read in: the most helpful first, the newest first, or by rating, highest or lowest, the
/// newest first within a star level.
enum ReviewOrder: String, CaseIterable {
    case helpful
    case newest
    case highest
    case lowest

    /// The order's words, as the sort menu lists them.
    var title: String {
        switch self {
        case .helpful: "Most helpful"
        case .newest: "Newest"
        case .highest: "Highest rating"
        case .lowest: "Lowest rating"
        }
    }

    /// Every order, as the sort menu takes them.
    static var options: [SortMenu.Option] {
        allCases.map { SortMenu.Option(id: $0.rawValue, title: Text(verbatim: $0.title)) }
    }

    /// Whether `first` comes before `second` in this order.
    func places(_ first: SampleReview, before second: SampleReview) -> Bool {
        switch self {
        case .helpful where first.helpfulCount != second.helpfulCount: first.helpfulCount > second.helpfulCount
        case .highest where first.rating != second.rating: first.rating > second.rating
        case .lowest where first.rating != second.rating: first.rating < second.rating
        default: first.daysAgo < second.daysAgo
        }
    }
}

/// What a person reads of a product's reviews: the star level and the topic they filter to, the order they read in,
/// the reviews they found helpful and those they reported. A value the page keeps; every change a person makes goes
/// through it.
struct ReviewList: Equatable {
    /// The star level the reviews are filtered to; nil for every level.
    var stars: Int?
    /// The identifier of the topic the reviews are filtered to; nil for every topic.
    var topic: String?
    /// The order the reviews are read in, by its raw value, as the sort menu sets it.
    var sort = ReviewOrder.helpful.rawValue
    /// What buyers rated the product: every rating, with or without words.
    let ratings: RatingSummary
    /// The reviews written, with or without words, in no order.
    private let reviews: [SampleReview]
    /// Whether the reviews have loaded, are loading, or failed to.
    private var loadPhase: ContentPhase
    private var helpful: Set<String> = []
    private var reported: Set<String> = []

    /// The reviews as `state` shows them: the featured product's ten, or none yet.
    init(_ state: ReviewsState) {
        reviews = state == .none ? [] : SampleShop.reviewSamples
        ratings = state == .none ? RatingSummary(average: 0, count: 0) : SampleShop.ratings
        loadPhase = switch state {
        case .loading: .loading
        case .failed: .failed
        default: .loaded
        }
        switch state {
        case .filtered:
            stars = 4
        case .topic:
            topic = "washing"
            sort = ReviewOrder.lowest.rawValue
        case .noMatches:
            stars = 1
            topic = "colour"
        default:
            break
        }
    }

    /// What the page shows: the reviews; the empty list where none match the filters or none are written yet;
    /// placeholders while they load; a failure to try again.
    var phase: ContentPhase {
        loadPhase == .loaded && matching.isEmpty ? .empty : loadPhase
    }

    /// The reviews of the star level and topic chosen, in the order chosen, each saying whether the person reported it.
    var shown: [ReviewSummary] {
        let order = ReviewOrder(rawValue: sort) ?? .helpful
        return matching.sorted { order.places($0, before: $1) }.map { review in
            var summary = review.summary
            summary.isReported = reported.contains(review.id)
            return summary
        }
    }

    /// The topics to filter by, each with how many reviews mention it.
    var topicOptions: [FilterFacet.Option] {
        SampleShop.reviewTopics.map { topic in
            FilterFacet.Option(
                id: topic.id,
                title: Text(verbatim: topic.title),
                count: reviews.count { $0.topics.contains(topic.id) }
            )
        }
    }

    /// The star level filtered to, as its token in the filters bar says it: "1 star", "4 stars"; nil for every level.
    var starsTitle: String? {
        stars.map { $0 == 1 ? "1 star" : "\($0) stars" }
    }

    /// Whether a star level or a topic narrows the reviews.
    var isFiltered: Bool {
        stars != nil || topic != nil
    }

    /// Whether anyone has written a review yet.
    var hasReviews: Bool {
        !reviews.isEmpty
    }

    /// Whether the person found the review with the identifier `id` helpful: a binding for its row. Marking one moves
    /// nothing: the order counts the others who found it helpful.
    subscript(isHelpful id: String) -> Bool {
        get { helpful.contains(id) }
        set {
            if newValue {
                helpful.insert(id)
            } else {
                helpful.remove(id)
            }
        }
    }

    /// Marks the review with the identifier `id` as reported by the person, once the report is sent.
    mutating func report(_ id: String) {
        reported.insert(id)
    }

    /// Clears the star level and the topic, so every review shows.
    mutating func clearFilters() {
        stars = nil
        topic = nil
    }

    /// Loads the reviews again after a failure.
    mutating func reload() {
        guard loadPhase == .failed else { return }
        loadPhase = .loaded
    }

    /// The reviews of the star level and topic chosen, in no order.
    private var matching: [SampleReview] {
        reviews.filter { review in
            (stars.map { review.rating == $0 } ?? true) && (topic.map { review.topics.contains($0) } ?? true)
        }
    }
}

/// A product's reviews: how it was rated, the reviews to read, filtered to a star level or a topic and sorted, with
/// each one's helpful mark and a way to report it, and a way to write one.
///
/// It fills the list template with a ``RatingBreakdown`` whose bars filter to a star level, beside the reviews on a
/// wide screen and above them on a narrow one, and whose "Write a review" opens a stand-in for writing one; a bar of
/// the star level filtered to, as a ``FilterToken`` that removes it, the topics reviews mention, as a ``ChipGroup``
/// with each topic's count, and a ``SortMenu``; and a ``ReviewRow`` for each review. Report opens the kit's
/// ``ReportForm``, and a review reported says so. Filters that match nothing say so and offer every review back, the
/// star level's token still there to remove alone while the breakdown is hidden; no reviews yet says that, and offers
/// to write the first.
struct ReviewsPage: View {
    @State private var list: ReviewList
    @State private var reporting: ReviewReport?
    @State private var isWriting = false

    /// The reviews in `state`. The state sets the page up once, as it opens; the shell draws a state it switches to
    /// afresh, with `.id(state)`.
    init(state: ReviewsState) {
        _list = State(initialValue: ReviewList(state))
    }

    var body: some View {
        ListTemplate(phase: list.phase) {
            ForEach(list.shown) { review in
                ReviewRow(review, isHelpful: $list[isHelpful: review.id]) {
                    reporting = ReviewReport(id: review.id)
                }
            }
        } filters: {
            if list.hasReviews {
                ReviewFilters(list: $list)
            }
        } summary: {
            RatingBreakdown(list.ratings, selection: $list.stars) {
                isWriting = true
            }
        } empty: {
            if list.hasReviews {
                EmptyState(
                    Text(verbatim: "No reviews match"),
                    systemImage: "line.3.horizontal.decrease.circle",
                    description: Text(verbatim: "Try another star rating or topic.")
                ) {
                    Button(String("Show All Reviews")) {
                        list.clearFilters()
                    }
                }
            } else {
                EmptyState(
                    Text(verbatim: "No reviews yet"),
                    systemImage: "text.bubble",
                    description: Text(verbatim: "Bought it? Tell others what you think.")
                ) {
                    Button(Self.writeTitle) {
                        isWriting = true
                    }
                }
            }
        } failure: {
            EmptyState(
                failure: Text(verbatim: "Couldn't load the reviews"),
                description: Text(verbatim: "Check your connection, then try again.")
            ) {
                list.reload()
            }
        }
        .navigationTitle(Text(verbatim: "Reviews"))
        .sheet(item: $reporting) { report in
            ReviewReportSheet { _ in
                list.report(report.id)
            }
        }
        .sheet(isPresented: $isWriting) {
            Self.writing
        }
    }

    /// What writing a review is called: the breakdown's button says it, and so do the button that offers to write the
    /// first and the screen both open.
    static let writeTitle = "Write a review"

    /// Writing a review, which the page shows as a stand-in: what it asks for.
    static var writing: StandInSheet {
        StandInSheet(
            title: writeTitle,
            heading: "Tell others what you think",
            systemImage: "square.and.pencil",
            message: "Rate it out of five stars, then say what you liked and what you didn't."
        )
    }
}

/// A review being reported, by its identifier: what a page's report sheet is for, on the reviews page and on a
/// product's.
struct ReviewReport: Identifiable {
    /// The review's identifier.
    let id: String
}

/// The bar above the reviews: the star level filtered to, to remove it, the topics they mention, to filter to one, and
/// their order; side by side where they fit, one over the other where they don't. The bar stays while no review
/// matches, when the breakdown, whose bars also clear the star level, is hidden.
private struct ReviewFilters: View {
    @Binding var list: ReviewList

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .bottom, spacing: theme.spacing.medium) {
                stars
                topics
                SortMenu(options: ReviewOrder.options, selection: $list.sort)
            }
            VStack(alignment: .leading, spacing: theme.spacing.small) {
                stars
                topics
                SortMenu(options: ReviewOrder.options, selection: $list.sort)
            }
        }
    }

    /// The star level filtered to, as a token that removes it; nothing for every level.
    @ViewBuilder private var stars: some View {
        if let title = list.starsTitle {
            FilterToken(title, id: "stars") {
                list.stars = nil
            }
        }
    }

    private var topics: some View {
        ChipGroup(String("Mentions"), options: list.topicOptions, selection: $list.topic, layout: .scrolling)
    }
}

/// The form a review's Report opens: why it's being reported, sent as the kit's report form sends it, then thanks, in
/// a sheet the person closes.
struct ReviewReportSheet: View {
    /// Why a review can be reported, in the shop's words.
    static let reasons = [
        ReportForm.Reason(id: "offTopic", title: Text(verbatim: "It isn't about this product")),
        ReportForm.Reason(id: "offensive", title: Text(verbatim: "It's rude or offensive")),
        ReportForm.Reason(id: "spam", title: Text(verbatim: "It's an ad or spam")),
        ReportForm.Reason(id: "personal", title: Text(verbatim: "It shares someone's personal details"))
    ]

    private let submit: @MainActor (String) -> Void

    @Environment(\.dismiss) private var dismiss

    /// A report whose sending runs `submit` with the reason chosen.
    init(submit: @escaping @MainActor (String) -> Void) {
        self.submit = submit
    }

    var body: some View {
        NavigationStack {
            ReportForm(Text(verbatim: "Why are you reporting this review?"), reasons: Self.reasons) { reasonID, _ in
                submit(reasonID)
            }
            .navigationTitle(Text(verbatim: "Report review"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String("Close")) {
                        dismiss()
                    }
                }
            }
        }
    }
}

#Preview("Reviews") {
    PagePreview(.reviews) { (state: ReviewsState) in
        ReviewsPage(state: state)
    }
}
