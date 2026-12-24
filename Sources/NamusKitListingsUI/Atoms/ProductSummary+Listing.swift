import Foundation
import NamusKitListings
import NamusKitUI
import SwiftUI

extension ProductSummary {
    /// What a product card shows of `listing` at `date`: its title as the owner wrote it, its cover photo, its price,
    /// a range and a period included, and whether it's sponsored then, by a paid placement active while it's live
    /// (``NamusKitListings/Listing/isSponsored(at:)``), so a paid listing is always labelled.
    ///
    /// The cover is the first photo, loaded by the address of the smaller copy the backend keeps of it
    /// (``NamusKitListings/Listing/Photo/thumbnailURL``), or by its own where the backend keeps none, and read by
    /// VoiceOver as its caption, or the title where it has none. A listing with no uploaded photo shows none. Whether
    /// the price is open to offers, and the listing's state, are the app's to show, as `notes` and `highlights`.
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
                (cover.thumbnailURL ?? cover.url).map { url in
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

    /// What the card pinned over a conversation about `listing` shows at `date`: what
    /// ``init(_:at:subtitle:notes:highlights:)`` shows, with where the listing stands as its first highlight, in
    /// `words`, once it's no longer live: "Sold" once its deal went through, and the app's word for a paused listing,
    /// such as "Reserved". The state is the one at `date`, so a listing past its expiry reads as expired before the
    /// backend says so.
    ///
    /// ```swift
    /// ProductCard(ProductSummary(conversationAbout: listing, at: now, words: words),
    ///             menuItems: actions.menuItems) { open(listing) } accessory: { EmptyView() }
    ///     .productCardStyle(.list)
    /// ```
    ///
    /// Pure value code: it writes nothing to the log.
    ///
    /// - Parameters:
    ///   - listing: The listing the conversation is about.
    ///   - date: The moment it's shown at, which decides its state and whether it's sponsored.
    ///   - words: What each state is called; the kit's own by default.
    ///   - lifecycle: The marketplace's lifecycle, which decides the state time leads to; the standard one by default.
    ///   - subtitle: A line under the title, such as its locality; none by default.
    ///   - notes: The app's notes after the price, such as "Negotiable"; none by default.
    ///   - highlights: The app's marks, after the state; none by default.
    public init(
        conversationAbout listing: Listing,
        at date: Date,
        words: ListingWords = .standard,
        lifecycle: ListingLifecycle = .standard,
        subtitle: Text? = nil,
        notes: [Highlight] = [],
        highlights: [Highlight] = []
    ) {
        let state = listing.state(at: date, lifecycle: lifecycle)
        let stateHighlight = state == .live ? [] : [Highlight(Text(words.state(state, listing.closing?.outcome)))]
        self.init(listing, at: date, subtitle: subtitle, notes: notes, highlights: stateHighlight + highlights)
    }
}
