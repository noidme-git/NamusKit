import Foundation

/// A listing a person saved, to find again: which listing, and when they saved it.
///
/// A person's saved listings are a set, one for each listing. One stays saved after the listing has gone, sold or
/// removed, until the person unsaves it.
public struct SavedListing: Sendable, Hashable, Identifiable, Codable {
    /// The listing saved.
    public var listingID: Listing.ID
    /// When the person saved it.
    public var savedDate: Date

    /// The saved listing's identifier: the listing's, since a person saves a listing once.
    public var id: Listing.ID { listingID }

    /// Creates a saved listing.
    ///
    /// - Parameters:
    ///   - listingID: The listing saved.
    ///   - savedDate: When the person saved it.
    public init(listingID: Listing.ID, savedDate: Date) {
        self.listingID = listingID
        self.savedDate = savedDate
    }
}
