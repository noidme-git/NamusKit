import NamusKitUI
import SwiftUI

/// What a product's buy box offers, and when: Add to Cart for a product for sale, Notify Me for one sold out or coming
/// soon, which the box's own button and the bar's both do.
extension ProductDetailChoices {
    /// Whether the page offers Notify Me in place of Add to Cart: once the product shows, where the product itself
    /// isn't for sale, whatever is chosen. A sold-out size of a product for sale offers no Notify Me.
    var offersNotify: Bool {
        showsProduct && !stock.isAvailable
    }

    /// The words of the buy button: Notify Me, Notified once asked, Add to Cart, or In Your Cart once added.
    var buyTitle: String {
        if offersNotify {
            return isNotified ? "Notified" : "Notify Me"
        }
        return isInCart ? "In Your Cart" : "Add to Cart"
    }

    /// The buy button's symbol: a bell, filled once asked, or a cart.
    var buySymbol: String {
        guard offersNotify else { return "cart.badge.plus" }
        return isNotified ? "bell.fill" : "bell"
    }

    /// Whether the buy button can be tapped: Notify Me always, Add to Cart as ``canAdd`` says.
    var canBuy: Bool {
        offersNotify || canAdd
    }

    /// What VoiceOver hears of the buy button besides its words: Notify Me as a toggle, on once the person asked, so
    /// it's heard that a second tap stops asking; Add to Cart as the button it is.
    var buyAccessibility: ViewAccessibility {
        offersNotify ? .toggle(isOn: isNotified) : ViewAccessibility()
    }

    /// When the buy box draws its header again: as it shows, then as its live deal ends, where its price leaves the
    /// deal's tone.
    var schedule: MomentsSchedule {
        MomentsSchedule(moments: dealEnd.map { [$0] } ?? [])
    }

    /// Asks to be told when the product is for sale, or stops asking; or adds it to the cart.
    mutating func buy() {
        if offersNotify {
            isNotified.toggle()
        } else {
            add()
        }
    }
}

extension ProductDetailState {
    /// How long a live deal runs on from when its page opens.
    static let dealLength: TimeInterval = 5 * 3_600 + 20 * 60
    /// How long a product coming soon is from coming, from when its page opens.
    static let comingIn: TimeInterval = 10 * 86_400

    /// The stock the state gives the product, opened at `now`: sold out, or coming soon on a day after it; nil to keep
    /// the product's own.
    func stock(openedAt now: Date) -> StockStatus? {
        switch self {
        case .outOfStock: .outOfStock
        case .comingSoon: .comingSoon(on: now.addingTimeInterval(Self.comingIn))
        case .variants, .unavailableSize, .deliverable, .notDeliverable, .noReviews, .deal, .loading, .failed: nil
        }
    }

    /// When the state's live deal ends, opened at `now`; nil for a state without one.
    func dealEnd(openedAt now: Date) -> Date? {
        self == .deal ? now.addingTimeInterval(Self.dealLength) : nil
    }
}

/// A product's buy box: its header, drawn again as a live deal ends, then the page's own buy button, which does what
/// the bar's does. The bar is held back until the box has scrolled away, so the two never show at once, unless the bar
/// always shows.
struct ProductBuyBox: View {
    let product: SampleProduct
    @Binding var choices: ProductDetailChoices

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.medium) {
            TimelineView(choices.schedule) { context in
                ProductDetailHeader(
                    product: product,
                    ratings: choices.ratings,
                    stock: choices.stock,
                    dealEnd: choices.dealEnd,
                    now: context.date
                )
            }
            // Until the product loads there's nothing to add, so no button to add it with.
            if choices.showsProduct {
                Button(choices.buyTitle) {
                    choices.buy()
                }
                .buttonStyle(.primary)
                .disabled(!choices.canBuy)
                .viewAccessibility(choices.buyAccessibility)
            }
        }
        .revealsBarOnceScrolledPast()
    }
}

/// The top of a product's page: its name as a heading, its price against its MRP, inclusive of all taxes, in the
/// deal's tone until a live deal ends, with a countdown to the deal's real end; that it's sold out or coming soon where
/// it is; and its rating, the same summary the page's breakdown shows.
struct ProductDetailHeader: View {
    let product: SampleProduct
    let ratings: RatingSummary
    /// Whether the product is for sale, as the page says: sold out or coming soon show under its price.
    let stock: StockStatus
    /// When its live deal ends; nil without a deal.
    var dealEnd: Date?
    /// The moment it's drawn at, which the price's tone is read at.
    let now: Date

    @Environment(\.resolvedTheme) private var theme

    /// The price's tone: the deal's until the deal ends; regular after it, and without one.
    private var tone: PriceTone {
        dealEnd.map { now < $0 } == true ? .deal : .regular
    }

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.small) {
            Text(verbatim: product.name)
                .textRole(.title)
                .viewAccessibility(ViewAccessibility(traits: .isHeader))
            PriceLabel(
                SampleShop.rupees(product.price),
                original: product.mrp > product.price ? SampleShop.rupees(product.mrp) : nil,
                originalCaption: Text(verbatim: "MRP"),
                caption: Text(verbatim: "Inclusive of all taxes"),
                emphasis: .prominent
            )
            .priceTone(tone)
            if let dealEnd {
                Countdown(until: dealEnd, endedText: Text(verbatim: "Deal ended"))
            }
            if !stock.isAvailable {
                StockStatusText(stock)
            }
            RatingIndicator(ratings)
        }
    }
}

/// A product's ratings, with a way to write a review, and the reviews of the rating chosen, each with a way to report
/// it, with a link to every review; a line saying a rating chosen has no reviews, or that there are none yet.
struct ProductReviews: View {
    @Binding var choices: ProductDetailChoices
    @Binding var reporting: ReviewReport?
    let write: () -> Void

    var body: some View {
        RatingBreakdown(choices.ratings, selection: $choices.ratingFilter, onWrite: write)
        if choices.listing.reviews.isEmpty {
            Text(verbatim: "No reviews yet. Bought it? Tell others what you think.")
                .textRole(.secondary)
        } else {
            UnreviewedRatingLine(chosen: choices.ratingFilter, reviews: choices.listing.reviews)
            ForEach(choices.shownReviews) { review in
                ReviewRow(review, isHelpful: $choices[isHelpful: review.id]) {
                    reporting = ReviewReport(id: review.id)
                }
            }
            NavigationLink {
                ReviewsPage(state: .reviews)
            } label: {
                Text(verbatim: "See All Reviews")
            }
            .buttonStyle(TextButtonStyle())
        }
    }
}

/// The line under a rating breakdown where the person chose a star level that none of the reviews has, as a product's
/// page and a store's reviews both say it; nothing otherwise.
struct UnreviewedRatingLine: View {
    /// The star level chosen; nil for every review.
    let chosen: Int?
    /// Every review the page holds.
    let reviews: [ReviewSummary]

    /// The star level `chosen` where there are `reviews` but none of that level; nil otherwise.
    static func stars(chosen: Int?, in reviews: [ReviewSummary]) -> Int? {
        guard let chosen, !reviews.isEmpty, !reviews.contains(where: { $0.rating == chosen }) else { return nil }
        return chosen
    }

    var body: some View {
        if let stars = Self.stars(chosen: chosen, in: reviews) {
            Text(verbatim: "No \(stars)-star reviews yet")
                .textRole(.secondary)
        }
    }
}

/// The store that sells a product, on its card, with Visit Store.
struct ProductStore: View {
    let visit: () -> Void

    var body: some View {
        ProviderCard(
            Store.name,
            photo: Store.photo,
            verifications: [.seller],
            rating: Store.rating,
            facts: [Store.shipsFrom],
            actions: [MenuAction(id: "visit", String("Visit Store"), systemImage: "storefront") { visit() }]
        )
    }
}

/// The shop's offers, a tile for each group, each opening the full list.
struct ProductOffers: View {
    let show: () -> Void

    var body: some View {
        Shelf(Text(verbatim: "Offers"), items: HomeFeed.offers) { offer in
            PromotionTile(
                Text(verbatim: offer.title),
                headline: Text(verbatim: offer.headline),
                detail: Text(verbatim: offer.detail),
                systemImage: offer.systemImage,
                index: offer.index,
                action: show
            )
        }
    }
}

/// Buyers' questions about a product, each with its most helpful answer, which can be marked helpful.
struct ProductQuestions: View {
    let questions: [QuestionSummary]
    @Binding var choices: ProductDetailChoices

    var body: some View {
        ForEach(questions) { question in
            QuestionAnswerRow(question, isHelpful: $choices[isHelpful: question.id])
        }
    }
}

/// Products like the one on the page, on a shelf of compact cards, each opening its own page.
struct ProductSimilar: View {
    let products: [SampleProduct]
    let open: (String) -> Void

    var body: some View {
        Shelf(Text(verbatim: "Similar Products"), items: products) { product in
            ProductCard(product.summary, onOpen: { open(product.id) })
                .productCardStyle(.compact)
        }
    }
}
