import SwiftUI

/// The samples of the molecules that show something: the price label, the rating indicator, the loaded image, the
/// failed empty state and the action bar.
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
}

/// One of the display molecules' samples, drawn with the theme above it.
struct DisplaySampleView: View {
    let sample: DisplaySample

    static let price = Price(amount: 499, currencyCode: "INR")
    static let original = Price(amount: 999, currencyCode: "INR")
    static let rating = RatingSummary(average: 4.3, count: 1_204)
    private static let photoSide: CGFloat = 120
    private static let barWidth: CGFloat = 340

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
        }
    }
}

/// The gallery's image loader: a symbol for every reference, standing in for a photo.
final class SampleImageLoader: ImageLoader {
    func image(for reference: ImageReference, pixelSize: CGSize) async throws -> Image {
        Image(systemName: "photo.artframe")
    }
}
