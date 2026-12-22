import Foundation

extension Listing {
    /// What a message about a listing carries of it: enough to show it in a conversation, and its identifier to open
    /// it.
    public struct Reference: Sendable, Hashable, Codable {
        /// The listing's identifier.
        public var id: Listing.ID
        /// The listing's title, as its owner wrote it.
        public var title: String
        /// The listing's price; nil when it has none.
        public var pricing: Pricing?
        /// Where the backend keeps the listing's cover photo; nil when it has none.
        public var coverURL: URL?

        /// Creates a reference.
        ///
        /// - Parameters:
        ///   - id: The listing's identifier.
        ///   - title: Its title.
        ///   - pricing: Its price; nil when it has none.
        ///   - coverURL: Where its cover photo is; nil when it has none.
        public init(id: Listing.ID, title: String, pricing: Pricing? = nil, coverURL: URL? = nil) {
            self.id = id
            self.title = title
            self.pricing = pricing
            self.coverURL = coverURL
        }

        /// A reference to `listing`: its identifier, title and price, and its first photo's copy on the backend as
        /// the cover.
        public init(_ listing: Listing) {
            self.init(
                id: listing.id,
                title: listing.content.title,
                pricing: listing.content.pricing,
                coverURL: listing.content.photos.first?.url
            )
        }
    }
}
