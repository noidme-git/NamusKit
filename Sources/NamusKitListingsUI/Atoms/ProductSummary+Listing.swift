import Foundation
import NamusKitListings
import NamusKitUI
import SwiftUI

extension ProductSummary {
    /// What a product card shows of `listing` at `date`: its title as the owner wrote it, its cover photo, its price,
    /// a range and a period included, and whether it's sponsored then, by a paid placement active while it's live
    /// (``NamusKitListings/Listing/isSponsored(at:)``), so a paid listing is always labelled.
    ///
    /// The cover is the first photo, loaded by its address, and read by VoiceOver as its caption, or the title where
    /// it has none. A listing with no uploaded photo shows none. Whether the price is open to offers, and the listing's
    /// state, are the app's to show, as `notes` and `highlights`.
    ///
    /// ```swift
    /// ProductCard(ProductSummary(listing, at: now, notes: listing.content.pricing?.isNegotiable == true
    ///     ? [Highlight(Text("Negotiable"))] : []))
    /// ```
    ///
    /// Pure value code: it writes nothing to the log.
    ///
    /// - Parameters:
    ///   - listing: The listing.
    ///   - date: The moment it's shown at, which decides whether it's sponsored.
    ///   - subtitle: A line under the title, such as its locality; none by default.
    ///   - notes: The app's notes after the price, such as "Negotiable"; none by default.
    ///   - highlights: The app's marks, such as its state for the owner; none by default.
    public init(
        _ listing: Listing,
        at date: Date,
        subtitle: Text? = nil,
        notes: [Highlight] = [],
        highlights: [Highlight] = []
    ) {
        let content = listing.content
        self.init(
            id: listing.id.rawValue,
            title: Text(verbatim: content.title),
            subtitle: subtitle,
            image: content.photos.first.flatMap { cover in
                cover.url.map { url in
                    ImageReference(
                        id: url.absoluteString,
                        accessibilityLabel: Text(verbatim: cover.caption ?? content.title)
                    )
                }
            },
            price: content.pricing.map(Pricing.init),
            notes: notes,
            highlights: highlights,
            isSponsored: listing.isSponsored(at: date)
        )
    }
}
