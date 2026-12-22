import NamusKitCore

/// A category of the marketplace's catalogue, such as bicycles, flats to rent or part-time work: its place in the
/// tree, its title and the schema its listings follow.
///
/// The catalogue comes from the backend; ``CategoryTree`` checks it as a whole before an app uses it.
public struct ListingCategory: Sendable, Hashable, Identifiable, Codable {
    /// The category's identifier, as the backend names it.
    public var id: ID
    /// The category it sits in; nil for a category at the top.
    public var parentID: ID?
    /// The category's name, in the backend's words.
    public var title: String
    /// What its listings hold; nil for a category that only groups others, which takes no listings.
    public var schema: ListingSchema?

    /// Creates a category.
    ///
    /// - Parameters:
    ///   - id: The category's identifier.
    ///   - parentID: The category it sits in; nil at the top.
    ///   - title: Its name, in the backend's words.
    ///   - schema: What its listings hold; nil for one that only groups others.
    public init(id: ID, parentID: ID? = nil, title: String, schema: ListingSchema? = nil) {
        self.id = id
        self.parentID = parentID
        self.title = title
        self.schema = schema
    }

    /// A category's identifier, as the backend names it: 1 to 128 bytes of UTF-8, compared as it is and never shown.
    public struct ID: TextIdentifier, RawRepresentable, Sendable, Hashable, Codable, CodingKeyRepresentable,
        CustomStringConvertible {
        /// The backend's text for the category.
        public let rawValue: String

        /// Creates a category's identifier from the backend's text; nil for empty text or text over 128 bytes.
        public init?(rawValue: String) {
            guard IdentifierLimits.wire.admits(rawValue) else { return nil }
            self.rawValue = rawValue
        }
    }
}
