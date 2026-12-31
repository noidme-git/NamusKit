import Foundation
import NamusKitCore

/// A change on its way to the marketplace's backend: what it asks, where it is, and when it was made.
///
/// Its identifier is the change's key: a backend applies each key once, and answers a repeat with its first answer,
/// so a change sent again after a lost answer happens once.
public struct ListingWrite: Sendable, Hashable, Identifiable, Codable {
    /// The change's identifier, and the key the backend applies it once under.
    public var id: ID
    /// What the change asks.
    public var request: Request
    /// Where the change is.
    public var state: State
    /// When the change was made.
    public var creationDate: Date

    /// Creates a change.
    ///
    /// - Parameters:
    ///   - id: Its identifier and key; a new one by default.
    ///   - request: What it asks.
    ///   - state: Where it is; waiting to be sent by default.
    ///   - creationDate: When it was made.
    public init(id: ID = ID(), request: Request, state: State = .waiting, creationDate: Date) {
        self.id = id
        self.request = request
        self.state = state
        self.creationDate = creationDate
    }

    /// What the change is about: the draft, listing, offer, saved search or photo it changes, so a screen can show
    /// it's on its way beside that thing. Saving a listing, or unsaving it, is about the listing.
    public var target: Target {
        switch request {
        case .create(let draftID, _, _): .draft(draftID)
        case .update(let listingID, _, _, _, _), .move(_, let listingID, _), .delete(let listingID),
             .setSaved(_, let listingID):
            .listing(listingID)
        case .offer(let step): .offer(step.offerID)
        case .saveSearch(let search): .savedSearch(search.id)
        case .deleteSearch(let searchID), .viewSearch(let searchID, _): .savedSearch(searchID)
        case .report(let report): .deprecatedReport(report.listingID)
        case .uploadPhoto(let photoID): .photo(photoID)
        case .deletePhoto(let photo): .photo(photo.id)
        }
    }

    /// A change's identifier, made on this device, which the backend applies the change once under: 1 to 128 bytes
    /// of UTF-8, compared as it is and never shown.
    public struct ID: TextIdentifier, RawRepresentable, Sendable, Hashable, Codable, CodingKeyRepresentable,
        CustomStringConvertible {
        /// The identifier's text.
        public let rawValue: String

        /// Creates a new, random identifier, for a change made on this device.
        public init() {
            self = .random()
        }

        /// Creates a change's identifier from its text; nil for empty text or text over 128 bytes.
        public init?(rawValue: String) {
            guard IdentifierLimits.wire.admits(rawValue) else { return nil }
            self.rawValue = rawValue
        }
    }

    // swiftlint:disable identifier_name - made in a category, viewed at a date: the words read best
    /// What a change asks the backend.
    public enum Request: Sendable, Hashable, Codable {
        /// Publish the draft as a new listing in the category.
        case create(ListingDraft.ID, in: ListingCategory.ID, ListingContent)
        /// Change a listing's content, from the draft that edits it, against the revision the edit began from.
        case update(Listing.ID, in: ListingCategory.ID, ListingContent, baseRevision: String?, draft: ListingDraft.ID)
        /// Make an owner's move on a listing, with how it closed when the move closes it.
        case move(Listing.Move, Listing.ID, closing: Listing.Closing?)
        /// Delete a listing.
        case delete(Listing.ID)
        /// Make or answer an offer.
        case offer(ListingOffer.Step)
        /// Save a search, or change one saved.
        case saveSearch(SavedSearch)
        /// Delete a saved search.
        case deleteSearch(SavedSearch.ID)
        /// Note that the person looked at a saved search's results at a date.
        case viewSearch(SavedSearch.ID, at: Date)
        /// Report a listing: a change the kit no longer makes, since a listing is reported through NamusKitModeration's
        /// report desk as its ``Listing/reportSubject``. The centre queues none, and drops one version 1 queued unsent.
        @available(
            *, deprecated, message: "Use NamusKitModeration's ReportDesk.file(_:) on Listing.reportSubject instead."
        )
        case report(ListingReport)
        /// Save a listing among the person's saved listings, or unsave it.
        case setSaved(Bool, for: Listing.ID)
        /// Upload a photo added to a draft on this device, whose bytes the device keeps.
        case uploadPhoto(Listing.Photo.ID)
        /// Delete a photo this device uploaded that nothing shows any more, as its upload gave it back.
        case deletePhoto(Listing.Photo)
    }
    // swiftlint:enable identifier_name

    /// What a change is about.
    public enum Target: Sendable, Hashable, Codable {
        /// A draft, which a new listing is made from.
        case draft(ListingDraft.ID)
        /// A listing.
        case listing(Listing.ID)
        /// An offer.
        case offer(ListingOffer.ID)
        /// A saved search.
        case savedSearch(SavedSearch.ID)
        /// A report of a listing: no change is about one any more, since the centre queues no report.
        @available(
            *, deprecated, message: "Use NamusKitModeration's ReportDesk.file(_:) on Listing.reportSubject instead."
        )
        case report(Listing.ID)
        /// A photo added on this device: its upload, and the deletion of its uploaded copy once nothing shows it.
        case photo(Listing.Photo.ID)
    }

    /// Where a change is.
    public enum State: Sendable, Hashable, Codable {
        /// Waiting to be sent.
        case waiting
        /// Being sent.
        case sending
        /// Done: the backend applied it.
        case applied
        /// Not done: the backend refused it, or it couldn't be sent, for this reason.
        case failed(ListingsError)
    }
}

extension ListingWrite.Target {
    /// ``report(_:)`` about the listing `id`: the deprecated case, named in this one place, for the target of a change
    /// that reports a listing. Its deprecation is ignored here alone, so the kit builds without the warning until the
    /// case goes.
    @diagnose(DeprecatedDeclaration, as: ignored)
    fileprivate static func deprecatedReport(_ id: Listing.ID) -> Self {
        .report(id)
    }
}
