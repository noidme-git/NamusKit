/// A part of a listing a person fills in, so a problem or a moderator's decision can point at it.
public enum ListingField: Sendable, Hashable, Codable {
    /// The category the listing is in.
    case category
    /// The title.
    case title
    /// The details.
    case details
    /// The price.
    case price
    /// The photos.
    case photos
    /// Where the thing is.
    case locality
    /// One of the category's attributes.
    case attribute(ListingAttribute.Key)
}
