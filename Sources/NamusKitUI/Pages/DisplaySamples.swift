import SwiftUI

/// The samples of the components that show something: the price label, the rating indicator, the loaded image, the
/// failed empty state, the action bar, the allowance meter and a message's receipt rows.
enum DisplaySample: String, CaseIterable {
    case priceLabel
    case priceLabelDiscounted
    case priceLabelUnavailable
    case ratingIndicator
    case ratingIndicatorCompact
    case ratingIndicatorEmpty
    case loadedImage
    case loadedImageConcealed
    case emptyStateFailure
    case actionBar
    case actionBarLoading
    case actionBarPrimaryDisabled
    case quotaMeter
    case quotaMeterExhausted
    case quotaMeterUnlimited
    case receiptRow
    case receiptRowMember
    case priceBreakdown
    case ratingBreakdown
    case ratingBreakdownEmpty
}

/// One of the display samples, drawn with the theme above it.
struct DisplaySampleView: View {
    let sample: DisplaySample

    static let price = Price(amount: 499, currencyCode: "INR")
    static let original = Price(amount: 999, currencyCode: "INR")
    static let rating = RatingSummary(average: 4.3, count: 1_204)
    static let ratings = RatingSummary(average: 4.3, count: 1_204, distribution: [5: 812, 4: 220, 3: 90, 2: 40, 1: 42])
    static let lines = [
        Fact(id: "items", label: Text(verbatim: "Items (3)"), value: .shown(Text(verbatim: "₹1,400"))),
        Fact(id: "delivery", label: Text(verbatim: "Delivery"), value: .shown(Text(verbatim: "Free"))),
        Fact(id: "packing", label: Text(verbatim: "Packing fee"), value: .shown(Text(verbatim: "₹40")))
    ]
    private static let photoSide: CGFloat = 120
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
        case .ratingIndicator:
            RatingIndicator(Self.rating)
        case .ratingIndicatorCompact:
            RatingIndicator(Self.rating, style: .compact)
        case .ratingIndicatorEmpty:
            RatingIndicator(RatingSummary(average: 0, count: 0))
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
        case .quotaMeter:
            RenewingQuotaSample()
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
            ReceiptRow(member: "Ada Lovelace", date: Self.moment)
                .frame(width: Self.rowWidth)
        case .priceBreakdown:
            PriceBreakdown(lines: Self.lines, total: Price(amount: 1_240, currencyCode: "INR"), savings: Self.original)
                .frame(width: Self.rowWidth)
        case .ratingBreakdown:
            RatingBreakdown(Self.ratings, selection: .constant(5)) {}
                .frame(width: Self.rowWidth)
        case .ratingBreakdownEmpty:
            RatingBreakdown(RatingSummary(average: 0, count: 0), selection: .constant(nil)) {}
                .frame(width: Self.rowWidth)
        }
    }
}

/// An allowance that renews four hours from when it first appears, so it counts down rather than starting again at each
/// update.
private struct RenewingQuotaSample: View {
    @State private var start = Date.now

    var body: some View {
        QuotaMeter(
            .limited(remaining: 3, total: 5, renewalDate: start.addingTimeInterval(4 * 60 * 60)),
            noun: Text(verbatim: "Super Likes")
        )
    }
}

/// The gallery's image loader: a symbol for every reference, standing in for a photo.
final class SampleImageLoader: ImageLoader {
    func image(for reference: ImageReference, pixelSize: CGSize) async throws -> Image {
        Image(systemName: "photo.artframe")
    }
}
