import Foundation
import NamusKitCore

/// A listing being written on this device: a new one, or an edit of one already out, kept until it's sent.
///
/// Its content is the owner's words, so it's personal data: code that logs writes only its ``id``, redacted.
public struct ListingDraft: Sendable, Hashable, Identifiable, Codable {
    /// The draft's identifier, made on this device.
    public var id: ID
    /// The listing the draft edits; nil for a new listing.
    public var listingID: Listing.ID?
    /// The listing's revision when the edit began, sent back with it; nil for a new listing, or a backend that keeps
    /// none.
    public var baseRevision: String?
    /// The category the listing is in; nil until the person picks one.
    public var categoryID: ListingCategory.ID?
    /// What the person has written so far.
    public var content: ListingContent
    /// When the draft was started.
    public var creationDate: Date
    /// When the draft last changed.
    public var modificationDate: Date
    /// Why the backend last refused the draft; nil once the person edits it again.
    public var refusal: ListingsError?

    /// Creates a draft.
    ///
    /// - Parameters:
    ///   - id: Its identifier; a new one by default.
    ///   - listingID: The listing it edits; nil for a new one.
    ///   - baseRevision: The listing's revision when the edit began; nil for none.
    ///   - categoryID: The category; nil until one is picked.
    ///   - content: What's written so far.
    ///   - creationDate: When it was started.
    ///   - modificationDate: When it last changed.
    ///   - refusal: Why the backend last refused it; nil for no refusal.
    public init(
        id: ID = ID(),
        listingID: Listing.ID? = nil,
        baseRevision: String? = nil,
        categoryID: ListingCategory.ID? = nil,
        content: ListingContent = ListingContent(),
        creationDate: Date,
        modificationDate: Date,
        refusal: ListingsError? = nil
    ) {
        self.id = id
        self.listingID = listingID
        self.baseRevision = baseRevision
        self.categoryID = categoryID
        self.content = content
        self.creationDate = creationDate
        self.modificationDate = modificationDate
        self.refusal = refusal
    }

    /// A draft's identifier, made on this device: 1 to 128 bytes of UTF-8, compared as it is and never shown.
    public struct ID: TextIdentifier, RawRepresentable, Sendable, Hashable, Codable, CodingKeyRepresentable,
        CustomStringConvertible {
        /// The identifier's text.
        public let rawValue: String

        /// Creates a new, random identifier, for a draft started on this device.
        public init() {
            self = .random()
        }

        /// Creates a draft's identifier from its text; nil for empty text or text over 128 bytes.
        public init?(rawValue: String) {
            guard IdentifierLimits.wire.admits(rawValue) else { return nil }
            self.rawValue = rawValue
        }
    }
}
