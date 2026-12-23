/// What a listing's owner writes: its title, details, price, attributes, photos and locality.
///
/// A draft edits it and the backend takes it; the category's ``ListingSchema`` says what it must hold
/// (``ListingSchema/problems(in:today:)``). Every word in it is the owner's, so it's personal data: code that logs
/// never writes it.
public struct ListingContent: Sendable, Hashable, Codable {
    /// The listing's title.
    public var title: String
    /// What the owner says about the thing, as long as the schema allows.
    public var details: String
    /// What the listing asks for; nil for none.
    public var pricing: Listing.Pricing?
    /// The values of the category's attributes, by attribute.
    public var attributes: [ListingAttribute.Key: AttributeValue]
    /// The listing's photos, the cover first.
    public var photos: [Listing.Photo]
    /// Where the thing is; nil when the owner gave no place.
    public var locality: Listing.Locality?

    /// Creates a listing's content.
    ///
    /// - Parameters:
    ///   - title: The title.
    ///   - details: What the owner says about the thing.
    ///   - pricing: What it asks for; nil for none.
    ///   - attributes: The values of the category's attributes.
    ///   - photos: The photos, the cover first.
    ///   - locality: Where the thing is; nil for no place.
    public init(
        title: String = "",
        details: String = "",
        pricing: Listing.Pricing? = nil,
        attributes: [ListingAttribute.Key: AttributeValue] = [:],
        photos: [Listing.Photo] = [],
        locality: Listing.Locality? = nil
    ) {
        self.title = title
        self.details = details
        self.pricing = pricing
        self.attributes = attributes
        self.photos = photos
        self.locality = locality
    }
}
