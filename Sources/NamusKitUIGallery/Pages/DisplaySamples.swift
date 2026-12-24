import NamusKitUI
import SwiftUI

/// The samples of the components that show something: the price label, the rating indicator, the loaded image, the
/// failed empty state, the action bar, the allowance meter, a message's receipt rows, a product's card, a cart's rows,
/// an order's lines to choose the returns from, a review's row, a list of offers, a question's row with its top
/// answer, the tiles of categories, the cards of saved collections, shelves of products, a shop's aisles beside what
/// each holds, one product's offers from several providers, and an order in a list of orders.
enum DisplaySample: String, CaseIterable {
    case priceLabel
    case priceLabelDiscounted
    case priceLabelUnavailable
    case priceLabelRange
    case priceLabelPerPeriod
    case priceLabelRangePerPeriod
    case priceLabelDeal
    case ratingIndicator
    case ratingIndicatorCompact
    case ratingIndicatorEmpty
    case ratingIndicatorPill
    case loadedImage
    case loadedImageConcealed
    case emptyStateFailure
    case emptyStateIllustration
    case actionBar
    case actionBarLoading
    case actionBarPrimaryDisabled
    case actionBarDisabledReason
    case actionBarLeading
    case actionBarSystemPrimary
    case categoryTileMarked
    case quotaMeter
    case quotaMeterRenewsInDays
    case quotaMeterExhausted
    case quotaMeterUnlimited
    case receiptRow
    case receiptRowMember
    case priceBreakdown
    case ratingBreakdown
    case ratingBreakdownEmpty
    case productCard
    case productCardList
    case productCardCompact
    case productCardSoldOut
    case productCardLoading
    case productCardAccessory
    case productCardInCart
    case productCardPriceRange
    case productCardPricePerPeriod
    case productCardPriceRangePerPeriod
    case promotionTile
    case promotionTileApplied
    case promotionTileUnavailable
    case cartRow
    case cartRowSaved
    case cartRowOutOfStock
    case cartRowChoosing
    case cartRowSelectable
    case cartRowDetailed
    case cartRowSummary
    case cartRowExtras
    case reviewRow
    case reviewRowReported
    case reviewRowVariant
    case promotionList
    case questionAnswerRow
    case categoryTile
    case collectionCard
    case orderRow
    case shelf
    case shelfLoading
    case shelfFailed
    case railSplit
    case listingRow
    case listingRowOutOfStock
}

/// One of the display samples, drawn with the theme above it.
struct DisplaySampleView: View {
    let sample: DisplaySample

    static let rating = RatingSummary(average: 4.3, count: 1_204)
    static let ratings = RatingSummary(average: 4.3, count: 1_204, distribution: [5: 812, 4: 220, 3: 90, 2: 40, 1: 42])
    /// A sponsored shirt on sale, rated, with few left, in six colours, delivered free, with two notes on its offers.
    static let product = ProductSummary(
        id: "sample-shirt",
        title: Text(verbatim: "Cotton shirt"),
        subtitle: Text(verbatim: "Indigo, slim fit"),
        image: ImageReference(id: "sample-photo", accessibilityLabel: Text(verbatim: "Blue cotton shirt")),
        price: Pricing(price),
        originalPrice: original,
        notes: [
            Highlight(Text(verbatim: "10% off with select bank cards"), systemImage: "creditcard"),
            Highlight(Text(verbatim: "Trade in an old shirt"), systemImage: "arrow.2.squarepath")
        ],
        delivery: DeliveryEstimate(isDeliverable: true, title: Text(verbatim: "Free delivery")),
        rating: rating,
        highlights: [Highlight(Text(verbatim: "Bestseller"), systemImage: "flame", tone: .warning)],
        stock: .limited(remaining: 3),
        isSponsored: true,
        swatches: [.color(.indigo), .color(.red), .color(.green), .color(.black), .color(.white), .color(.gray)]
    )
    /// The same shirt, not sponsored and sold out.
    static var soldOut: ProductSummary {
        var product = product
        product.isSponsored = false
        product.stock = .outOfStock
        return product
    }
    /// The shirt in the cart, cheaper than when it was added.
    static let cartLine = CartLine(
        id: "sample-line",
        title: Text(verbatim: "Cotton shirt"),
        details: Text(verbatim: "Indigo, M"),
        image: ImageReference(id: "sample-photo"),
        price: price,
        originalPrice: original,
        previousPrice: Price(amount: 599, currencyCode: "INR"),
        stock: .limited(remaining: 3)
    )
    /// The shirt in the cart, sold out.
    static var soldOutLine: CartLine {
        var line = cartLine
        line.previousPrice = nil
        line.stock = .outOfStock
        return line
    }
    /// Four stars from a verified buyer, with a title, words and two photos, which twelve others found helpful.
    static let review = ReviewSummary(
        id: "sample-review",
        rating: 4,
        title: Text(verbatim: "Fits well"),
        body: Text(verbatim: "Soft cotton that keeps its shape after washing. The indigo is darker than shown."),
        author: Text(verbatim: "Asha"),
        date: moment,
        verification: .purchase,
        photos: [
            GalleryItem(id: "sample-worn", image: ImageReference(id: "sample-photo")),
            GalleryItem(id: "sample-clip", image: ImageReference(id: "sample-photo"), kind: .video(length: .seconds(9)))
        ],
        otherHelpfulCount: 12
    )
    /// Five stars from a verified buyer, about the size and colour they bought.
    static let variantReview = ReviewSummary(
        id: "sample-variant",
        rating: 5,
        body: Text(verbatim: "Roomy enough to wear over a tee."),
        author: Text(verbatim: "A buyer"),
        date: moment,
        verification: .purchase,
        variant: Text(verbatim: "Size L, Indigo")
    )
    /// Three stars without a title, words or photos, which the person reading reported.
    static let reportedReview = ReviewSummary(
        id: "sample-reported",
        rating: 3,
        author: Text(verbatim: "A buyer"),
        date: moment,
        isReported: true
    )
    private static let photoSide: CGFloat = 120
    private static let cardWidth: CGFloat = 180
    private static let barWidth: CGFloat = 340
    private static let rowWidth: CGFloat = 280
    /// Monday, 30 November 2026, 00:53 UTC: a fixed moment, so the dated samples draw the same each time.
    static let moment = Date(timeIntervalSince1970: 1_796_000_000)

    @State private var loader = SampleImageLoader()

    var body: some View {
        switch sample {
        case .priceLabel:
            PriceLabel(Self.price)
        case .priceLabelDiscounted:
            // The samples' words are shown as they are, so they never reach the kit's String Catalog.
            PriceLabel(
                Self.price,
                original: Self.original,
                originalCaption: Text(verbatim: "MRP"),
                caption: Text(verbatim: "Incl. of all taxes"),
                emphasis: .prominent
            )
        case .priceLabelUnavailable:
            PriceLabel(Self.price, isAvailable: false)
        case .priceLabelRange:
            // Before a size or colour is chosen: the lowest price and the highest.
            PriceLabel(Self.range)
        case .priceLabelPerPeriod:
            // A price paid each month, under the app's caption.
            PriceLabel(Self.rent, caption: Text(verbatim: "Rent"))
        case .priceLabelRangePerPeriod:
            // From the lowest to the highest, each paid every month.
            PriceLabel(Self.rents, caption: Text(verbatim: "Rent"))
        case .priceLabelDeal:
            // A deal beside its reference price, and the price members pay under it.
            PriceLabel(
                Self.price,
                original: Self.original,
                originalCaption: Text(verbatim: "MRP"),
                secondPrice: PriceLabel.SecondPrice(Self.memberPrice, caption: Text(verbatim: "for members")),
                emphasis: .prominent
            )
            .priceTone(.deal)
        case .ratingIndicator:
            RatingIndicator(Self.rating)
        case .ratingIndicatorCompact:
            RatingIndicator(Self.rating, style: .compact)
        case .ratingIndicatorEmpty:
            RatingIndicator(RatingSummary(average: 0, count: 0))
        case .ratingIndicatorPill:
            RatingIndicator(Self.rating)
                .ratingIndicatorStyle(.pill(tone: .success))
        case .loadedImage:
            LoadedImage(ImageReference(id: "sample-photo", accessibilityLabel: Text(verbatim: "Blue cotton shirt")))
                .frame(width: Self.photoSide, height: Self.photoSide)
                .imageLoader(loader)
        case .loadedImageConcealed:
            LoadedImage(nil)
                .frame(width: Self.photoSide, height: Self.photoSide)
        case .emptyStateFailure:
            EmptyState(
                failure: Text(verbatim: "Couldn't load your orders"),
                description: Text(verbatim: "Check your connection.")
            ) {}
        case .emptyStateIllustration:
            EmptyState(
                Text(verbatim: "No orders yet"),
                illustration: ImageReference(id: "sample-photo"),
                description: Text(verbatim: "What you buy shows here.")
            )
            .imageLoader(loader)
        case .actionBar:
            ActionBar(
                primary: BarAction(Text(verbatim: "Buy now")) {},
                secondary: BarAction(Text(verbatim: "Add to cart")) {}
            ) {
                PriceLabel(Self.price)
            }
            .frame(width: Self.barWidth)
        case .actionBarLoading:
            ActionBar(isLoading: true, primary: BarAction(Text(verbatim: "Send request")) {})
                .frame(width: Self.barWidth)
        case .actionBarPrimaryDisabled:
            // The primary action waits, such as for an address, while the secondary stays live.
            ActionBar(
                primary: BarAction(Text(verbatim: "Place order"), isEnabled: false) {},
                secondary: BarAction(Text(verbatim: "Save for later")) {}
            ) {
                PriceLabel(Self.price)
            }
            .frame(width: Self.barWidth)
        case .actionBarDisabledReason:
            ReturnClosedBarSample()
                .frame(width: Self.barWidth)
        case .actionBarLeading:
            LeadingActionsBarSample()
                .frame(width: Self.barWidth)
        case .actionBarSystemPrimary:
            SystemPrimaryBarSample()
                .frame(width: Self.barWidth)
        case .categoryTileMarked:
            MarkedCategoryTilesSample()
                .frame(width: Self.rowWidth)
        case .quotaMeter:
            RenewingQuotaSample()
                .frame(width: Self.rowWidth)
        case .quotaMeterRenewsInDays:
            // In its last week, the days until it renews: "Renews in 5 days".
            RenewingQuotaSample(renewsAfter: 5 * 24 * 60 * 60)
                .frame(width: Self.rowWidth)
        case .quotaMeterExhausted:
            QuotaMeter(.limited(remaining: 0, total: 30), noun: Text(verbatim: "Contacts you can view"))
                .frame(width: Self.rowWidth)
        case .quotaMeterUnlimited:
            QuotaMeter(.unlimited, noun: Text(verbatim: "Likes"))
                .frame(width: Self.rowWidth)
        case .receiptRow:
            ReceiptRow(.read, date: Self.moment)
                .frame(width: Self.rowWidth)
        case .receiptRowMember:
            ReceiptRow(member: "Anya Lal", date: Self.moment)
                .frame(width: Self.rowWidth)
        case .priceBreakdown:
            PriceBreakdown(lines: Self.lines, total: Price(amount: 1_240, currencyCode: "INR"), savings: Self.savings)
                .frame(width: Self.rowWidth)
        case .ratingBreakdown:
            RatingBreakdown(Self.ratings, selection: .constant(5)) {}
                .frame(width: Self.rowWidth)
        case .ratingBreakdownEmpty:
            RatingBreakdown(RatingSummary(average: 0, count: 0), selection: .constant(nil)) {}
                .frame(width: Self.rowWidth)
        case .productCard:
            ProductCardSample()
                .frame(width: Self.cardWidth)
                .imageLoader(loader)
        case .productCardList:
            ProductCardSample()
                .productCardStyle(.list)
                .frame(width: Self.barWidth)
                .imageLoader(loader)
        case .productCardPriceRange, .productCardPricePerPeriod, .productCardPriceRangePerPeriod:
            if let product = sample.pricedProduct {
                ProductCard(product) {}
                    .frame(width: Self.cardWidth)
                    .imageLoader(loader)
            }
        case .productCardCompact:
            ProductCard(Self.product) {}
                .productCardStyle(.compact)
                .frame(width: Self.photoSide)
                .imageLoader(loader)
        case .productCardSoldOut:
            ProductCard(Self.soldOut, isSaved: .constant(true), onAdd: {}, onOpen: {})
                .frame(width: Self.cardWidth)
                .imageLoader(loader)
        case .productCardLoading:
            // While the app's products load, it draws placeholder ones under a skeleton.
            ProductCard(Self.product) {}
                .skeleton(true)
                .frame(width: Self.cardWidth)
        case .productCardAccessory, .productCardInCart:
            productCardSample(sample)
                .frame(width: Self.cardWidth)
                .imageLoader(loader)
        case .promotionTile:
            PromotionTile(
                Text(verbatim: "Card offers"),
                headline: Text(verbatim: "Up to ₹750 off with select debit cards"),
                detail: Text(verbatim: "4 offers"),
                systemImage: "creditcard",
                index: 0
            ) {}
            .frame(width: Self.cardWidth)
        case .promotionTileApplied:
            PromotionTile(
                Text(verbatim: "Cashback"),
                headline: Text(verbatim: "₹50 back on orders over ₹999"),
                systemImage: "arrow.uturn.backward.circle",
                isApplied: true,
                index: 1
            ) {}
            .frame(width: Self.cardWidth)
        case .promotionTileUnavailable:
            PromotionTile(
                Text(verbatim: "Partner offer"),
                headline: Text(verbatim: "Free delivery with a partner plan"),
                systemImage: "shippingbox",
                unavailableReason: Text(verbatim: "Not on this order"),
                index: 2
            ) {}
            .frame(width: Self.cardWidth)
        case .cartRow:
            CartRowSample()
                .frame(width: Self.barWidth)
                .imageLoader(loader)
        case .cartRowSaved:
            CartRow(savedForLater: Self.cartLine, onMoveToCart: {}, onRemove: {})
                .frame(width: Self.barWidth)
                .imageLoader(loader)
        case .cartRowOutOfStock:
            CartRow(Self.soldOutLine, quantity: .constant(1), onSaveForLater: {}, onRemove: {})
                .frame(width: Self.barWidth)
                .imageLoader(loader)
        case .cartRowChoosing:
            ReturnLinesSample()
                .frame(width: Self.barWidth)
                .imageLoader(loader)
        case .cartRowSelectable:
            CartRowSelectableSample()
                .frame(width: Self.barWidth)
                .imageLoader(loader)
        case .cartRowDetailed:
            CartRowDetailedSample()
                .frame(width: Self.barWidth)
                .imageLoader(loader)
        case .cartRowSummary:
            // A line of an order about to be placed: how many, and what stops it being ordered.
            CartRow(Self.summaryLine, quantity: 2)
                .frame(width: Self.barWidth)
                .imageLoader(loader)
        case .cartRowExtras:
            // At the most one order may hold, installation attached, which the app removes, and the app's own action.
            CartRow(
                Self.extrasLine,
                quantity: .constant(2),
                onSaveForLater: {},
                actions: [MenuAction(id: "share", Text(verbatim: "Share"), perform: {})],
                onRemoveAddOn: { _ in },
                onRemove: {}
            )
            .frame(width: Self.barWidth)
            .imageLoader(loader)
        case .reviewRow:
            ReviewRowSample()
                .frame(width: Self.barWidth)
                .imageLoader(loader)
        case .reviewRowReported:
            ReviewRow(Self.reportedReview, isHelpful: .constant(false)) {}
                .frame(width: Self.barWidth)
        case .reviewRowVariant:
            ReviewRow(Self.variantReview, isHelpful: .constant(false)) {}
                .frame(width: Self.barWidth)
        case .promotionList:
            // Apply and Remove are the app's work: the sample's do nothing.
            PromotionList(
                String("Offers"),
                promotions: Self.offers,
                endedTitle: Text(verbatim: "Used and expired"),
                onApply: { _ in },
                onRemove: { _ in }
            )
            .frame(width: Self.sectionWidth)
        case .questionAnswerRow:
            QuestionAnswerRow(
                Self.question,
                isHelpful: .constant(true),
                onSeeAllAnswers: {},
                onAnswer: {},
                onReport: {}
            )
            .frame(width: Self.sectionWidth)
        case .categoryTile:
            // The first tile the category shown; the pictures placeholders, as while they load.
            HStack(alignment: .top) {
                CategoryTile(String("Shoes"), image: nil, isSelected: true) {}
                CategoryTile(String("Home and kitchen"), image: nil) {}
                CategoryTile(String("Books"), image: nil) {}
            }
            .frame(width: Self.sectionWidth)
        case .collectionCard:
            // A shared list with Share, and a private one with no covers yet, which shows the placeholder.
            HStack(alignment: .top) {
                CollectionCard(String("Birthday ideas"), count: 12, covers: [], isShared: true) {} onShare: {}
                CollectionCard(String("Kitchen"), count: 1, covers: []) {}
            }
            .frame(width: Self.sectionWidth)
        case .orderRow:
            // A delivered order of four lines, two shown and the rest counted, with the app's actions.
            OrderRow(Self.order, actions: Self.orderActions) {}
                .frame(width: Self.sectionWidth)
                .imageLoader(loader)
        case .shelf, .shelfLoading, .shelfFailed:
            shelfSample(sample)
        case .railSplit, .listingRow, .listingRowOutOfStock:
            railOrOfferSample(sample)
        }
    }
}

/// An allowance that renews `renewsAfter` from when it first appears, four hours by default, so it counts down rather
/// than starting again at each update; renewing in its last week, it says how many days are left.
private struct RenewingQuotaSample: View {
    var renewsAfter: TimeInterval = 4 * 60 * 60

    @State private var start = Date.now

    var body: some View {
        QuotaMeter(
            .limited(remaining: 3, total: 5, renewalDate: start.addingTimeInterval(renewsAfter)),
            noun: Text(verbatim: "Highlights")
        )
    }
}

/// A product's card whose heart and plus button change what it shows, as an app's state would.
private struct ProductCardSample: View {
    @State private var isSaved = false
    @State private var isInCart = false

    var body: some View {
        ProductCard(
            DisplaySampleView.product,
            isSaved: $isSaved,
            isInCart: isInCart,
            onAdd: { isInCart = true },
            onExplainSponsored: {},
            onOpen: {}
        )
    }
}

/// A cart's row whose stepper changes the quantity, as an app's state would.
private struct CartRowSample: View {
    @State private var quantity = 1

    var body: some View {
        CartRow(DisplaySampleView.cartLine, quantity: $quantity, onSaveForLater: {}, onRemove: {})
    }
}

/// An order's lines in a group a person chooses the ones to return from, the shirt chosen and the trousers past their
/// window, as an app's state would hold them.
private struct ReturnLinesSample: View {
    /// Trousers bought in the shirt's order, past the window for returning them.
    static let closedLine = CartLine(
        id: "sample-line-closed",
        title: Text(verbatim: "Linen trousers"),
        details: Text(verbatim: "Sand, 32"),
        image: ImageReference(id: "sample-photo"),
        price: Price(amount: 1_299, currencyCode: "INR")
    )

    @State private var returned: Set<CartLine.ID> = [DisplaySampleView.cartLine.id]

    var body: some View {
        ChoiceGroup(
            String("Items to return"),
            options: [DisplaySampleView.cartLine, Self.closedLine],
            selection: $returned
        ) { line in
            CartRow(line)
        } disabledReason: { line in
            line.id == Self.closedLine.id ? Text(verbatim: "Return window closed on 3 Dec") : nil
        }
    }
}

/// A cart's row the person chose, in a cart where people choose the lines to buy now and change their options: its
/// checkbox and its stepper change what it shows, as an app's state would.
private struct CartRowSelectableSample: View {
    @State private var quantity = 1
    @State private var isSelected = true

    var body: some View {
        CartRow(
            DisplaySampleView.cartLine,
            quantity: $quantity,
            isSelected: $isSelected,
            onChangeVariant: {},
            onSaveForLater: {},
            onRemove: {}
        )
    }
}

/// A cart's row for a line that says everything a line can: a mark, who sells it, its delivery, the words before its
/// original price and its offers, delivered two days from when it first appears, so the day it names stays ahead.
private struct CartRowDetailedSample: View {
    @State private var quantity = 1
    @State private var start = Date.now

    var body: some View {
        let day = start.addingTimeInterval(2 * 24 * 60 * 60)
        CartRow(DisplaySampleView.detailedLine(arrivingOn: day), quantity: $quantity, onSaveForLater: {}, onRemove: {})
    }
}

/// A review's row whose Helpful chip changes the count, as an app's state would.
private struct ReviewRowSample: View {
    @State private var isHelpful = false

    var body: some View {
        ReviewRow(DisplaySampleView.review, isHelpful: $isHelpful) {}
    }
}

/// An order past its return window: the bar says why Return can't be taken, while Exchange stays live.
private struct ReturnClosedBarSample: View {
    var body: some View {
        ActionBar(
            primary: BarAction(
                Text(verbatim: "Return"),
                disabledReason: Text(verbatim: "Return window closed on 2 Dec")
            ) {},
            secondary: BarAction(Text(verbatim: "Exchange")) {}
        )
    }
}

/// A shop's Store and Chat before its two buttons: icon buttons where the bar has room for them, else one menu.
private struct LeadingActionsBarSample: View {
    var body: some View {
        ActionBar(
            leading: [
                BarAction(Text(verbatim: "Store"), systemImage: "storefront") {},
                BarAction(Text(verbatim: "Chat"), systemImage: "bubble.left") {}
            ],
            primary: BarAction(Text(verbatim: "Buy now")) {},
            secondary: BarAction(Text(verbatim: "Add to cart")) {}
        )
    }
}

/// A button the system draws as the primary, in its own look: the bar gives it room and its buttons' height.
private struct SystemPrimaryBarSample: View {
    var body: some View {
        ActionBar {
            Button(String("Pay")) {}
                .buttonStyle(.borderedProminent)
        } summary: {
            PriceLabel(DisplaySampleView.price)
        }
    }
}

/// A new category with the app's badge, beside one that can't be shopped now.
private struct MarkedCategoryTilesSample: View {
    var body: some View {
        HStack(alignment: .top) {
            CategoryTile(String("Fresh"), image: nil, badge: Text(verbatim: "NEW")) {}
            CategoryTile(String("Gifts"), image: nil, isAvailable: false) {}
        }
    }
}

/// The gallery's image loader: a symbol for every reference, standing in for a photo.
final class SampleImageLoader: ImageLoader {
    func image(for reference: ImageReference, pixelSize: CGSize) async throws -> Image {
        Image(systemName: "photo.artframe")
    }
}

extension DisplaySample {
    /// The product this sample's card prices: a shirt sold in sizes from 899 to 1,299 Indian rupees, a bike hired at
    /// 899 a week, or bikes in every size hired from 899 to 1,299 a week; nil for the samples of other components. The
    /// one place the gallery and the tests that read it take each priced card's product from.
    var pricedProduct: ProductSummary? {
        let rupees = { (amount: Decimal) in Price(amount: amount, currencyCode: "INR") }
        switch self {
        case .productCardPriceRange:
            return ProductSummary(
                id: "sample-shirts",
                title: Text(verbatim: "Cotton shirt, every size"),
                image: ImageReference(id: "sample-photo"),
                price: Pricing(price: rupees(899), highestPrice: rupees(1_299)),
                isSponsored: false
            )
        case .productCardPricePerPeriod:
            return ProductSummary(
                id: "sample-bike-hire",
                title: Text(verbatim: "Road bike to hire"),
                image: ImageReference(id: "sample-photo"),
                price: Pricing(amount: 899, currencyCode: "INR", period: .week),
                isSponsored: false
            )
        case .productCardPriceRangePerPeriod:
            return ProductSummary(
                id: "sample-bikes-hire",
                title: Text(verbatim: "Road bikes to hire, every size"),
                image: ImageReference(id: "sample-photo"),
                price: Pricing(price: rupees(899), highestPrice: rupees(1_299), period: .week),
                isSponsored: false
            )
        default:
            return nil
        }
    }
}
