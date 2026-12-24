import Foundation
import NamusKitListings
import NamusKitUI
import SwiftUI

extension ThreadSummary.Subject {
    /// What a conversation about a listing is about, as a chat row shows it: the listing's title as its owner wrote
    /// it, its cover photo, loaded by its address, and its price, a range and a period included.
    ///
    /// The photo has no label of its own: VoiceOver reads the title already.
    ///
    /// ```swift
    /// ThreadSummary(id: conversation.id, title: seller.name, subject: ThreadSummary.Subject(reference))
    /// ```
    ///
    /// Pure value code: it writes nothing to the log.
    ///
    /// - Parameter reference: The listing, as a conversation carries it.
    public init(_ reference: Listing.Reference) {
        self.init(
            Text(verbatim: reference.title),
            image: reference.coverURL.map { ImageReference(id: $0.absoluteString) },
            price: reference.pricing.map(Pricing.init)
        )
    }
}
