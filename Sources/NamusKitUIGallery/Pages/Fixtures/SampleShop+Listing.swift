import NamusKitUI
import SwiftUI

/// What a product's page shows of it beyond its card: its photos, the options it comes in, what it's made of, the
/// declarations the sample makes about it, and what buyers made of it.
///
/// The featured kurta has all of these. Another product has its own photo, the declarations of its prices and its own
/// rating, and leaves out what the sample doesn't know of it: options to choose, details, a count for each star level
/// and reviews, so its page shows none of them rather than the kurta's.
struct SampleListing: Equatable {
    /// Its photos and videos, in the gallery's order.
    let gallery: [GalleryItem]
    /// The options it comes in, in the picker's order; none for a product sold one way.
    let variants: [VariantDimension]
    /// What it's made of and how to care for it; none where the sample doesn't say.
    let details: [Fact]
    /// What the sample declares about it, as ``SampleShop/declarations(of:)`` lists them.
    let declarations: [Fact]
    /// What buyers rated it, with a count for each star level where the sample has them: what the page's header and
    /// its breakdown both show.
    var ratings: RatingSummary
    /// Buyers' reviews, in the order the sample has them; none where there are none, or the sample has none.
    var reviews: [ReviewSummary]

    /// Whether the page shows the ratings' breakdown and the reviews: where the sample counts each star level, or
    /// where nobody has rated the product yet, which the breakdown says.
    var showsReviews: Bool {
        ratings.isEmpty || !ratings.distribution.isEmpty
    }
}

extension SampleShop {
    /// What `product`'s page shows of it: the featured kurta's photos, sizes and colours, details, declarations,
    /// ratings and ten reviews; or another product's own photo, price declarations and rating.
    static func listing(of product: SampleProduct) -> SampleListing {
        guard product.id == featured.id else {
            return SampleListing(
                gallery: [GalleryItem(
                    id: product.id,
                    image: ImageReference(id: product.id, accessibilityLabel: Text(verbatim: product.name))
                )],
                variants: [],
                details: [],
                declarations: declarations(of: product),
                ratings: product.ratingSummary,
                reviews: []
            )
        }
        return SampleListing(
            gallery: gallery,
            variants: variants,
            details: details,
            declarations: declarations(of: product),
            ratings: ratings,
            reviews: reviewSamples.map(\.summary)
        )
    }
}
