import Foundation
import NamusKitCore
import NamusKitModeration

/// A listing on a marketplace: something for sale, a home to rent, a job or a service, as its owner wrote it and as
/// the marketplace holds it now.
///
/// The backend is the authority on every field: a listing is what it last said, with the moves time makes applied
/// on top (``Listing/state(at:lifecycle:)``). The owner's words are in ``content``; the rest is the marketplace's.
///
/// ```swift
/// if listing.isSponsored(at: now) { showSponsoredMark() }
/// let moves = ListingLifecycle.standard.ownerMoves(for: listing, at: now)
/// ```
///
/// Pure value code: it doesn't log, and code that logs a listing writes only its ``id``, redacted.
public struct Listing: Sendable, Hashable, Identifiable, Codable {
    /// The listing's identifier, as the backend names it.
    public var id: ID
    /// The person who posted the listing: the only one who may move it as its owner.
    public var owner: PersonID
    /// The category the listing is in, whose schema its content follows.
    public var categoryID: ListingCategory.ID
    /// What the owner wrote: the title, details, price, attributes, photos and locality.
    public var content: ListingContent
    /// Where the listing is in its life, as the backend last said.
    public var state: State
    /// When the listing first went live; nil until it has.
    public var postedDate: Date?
    /// When the listing last changed.
    public var modificationDate: Date
    /// When the listing leaves the results unless it's renewed; nil when it never expires.
    public var expirationDate: Date?
    /// How the listing was closed; nil while it's open.
    public var closing: Closing?
    /// The marketplace's latest decision about the listing, with the fields at fault and the category it was moved
    /// from; nil when it made none.
    public var moderation: ListingModeration?
    /// The warning to show before the listing, as the person's ``ListingVisibility`` decided when it was read; nil to
    /// show it as it is.
    public var warning: ContentWarning?
    /// The placements that show the listing above others, paid or free, past and present.
    public var placements: [Placement]
    /// How many people viewed, saved and asked about the listing; nil when the backend doesn't say.
    public var statistics: Statistics?
    /// The backend's version of the listing, sent back with an edit; nil when it keeps none.
    ///
    /// What it holds and whether an edit made against an older one is refused are the backend's business: a kit
    /// only keeps it and hands it back.
    public var revision: String?

    /// Creates a listing.
    ///
    /// - Parameters:
    ///   - id: The listing's identifier.
    ///   - owner: The person who posted it.
    ///   - categoryID: The category it's in.
    ///   - content: What the owner wrote.
    ///   - state: Where it is in its life.
    ///   - postedDate: When it first went live; nil until it has.
    ///   - modificationDate: When it last changed.
    ///   - expirationDate: When it leaves the results unless renewed; nil when it never expires.
    ///   - closing: How it was closed; nil while it's open.
    ///   - moderation: The marketplace's latest decision; nil when it made none.
    ///   - warning: The warning to show before it; nil, the default, to show it as it is.
    ///   - placements: The placements that show it above others.
    ///   - statistics: Its views, saves and inquiries; nil when unknown.
    ///   - revision: The backend's version of it; nil when the backend keeps none.
    public init(
        id: ID,
        owner: PersonID,
        categoryID: ListingCategory.ID,
        content: ListingContent,
        state: State,
        postedDate: Date? = nil,
        modificationDate: Date,
        expirationDate: Date? = nil,
        closing: Closing? = nil,
        moderation: ListingModeration? = nil,
        warning: ContentWarning? = nil,
        placements: [Placement] = [],
        statistics: Statistics? = nil,
        revision: String? = nil
    ) {
        self.id = id
        self.owner = owner
        self.categoryID = categoryID
        self.content = content
        self.state = state
        self.postedDate = postedDate
        self.modificationDate = modificationDate
        self.expirationDate = expirationDate
        self.closing = closing
        self.moderation = moderation
        self.warning = warning
        self.placements = placements
        self.statistics = statistics
        self.revision = revision
    }

    /// Whether the listing is shown as an ad at `date`: it's live and not past its expiration date, and a paid
    /// placement is active then.
    ///
    /// A paid placement is an ad, so a listing it lifts always carries the sponsored mark, and there's no switch to
    /// show it without one. A free placement lifts a listing without the mark.
    public func isSponsored(at date: Date) -> Bool {
        isLive(at: date) && placements.contains { $0.isPaid && $0.isActive(at: date) }
    }

    /// Whether the listing is live at `date`: its state is live and its expiration date, if it has one, is later.
    ///
    /// The one rule for a listing that takes offers and shows as an ad, whatever lifecycle the app follows.
    func isLive(at date: Date) -> Bool {
        state == .live && expirationDate.map { date < $0 } ?? true
    }

    /// The listing as NamusKitModeration names what's reported, labelled or hidden: an item, by the listing's
    /// identifier, owned by its owner. File a report on it through the report desk, and decide whether to show it with
    /// a `VisibilityPolicy`.
    public var reportSubject: ReportSubject {
        guard let id = ContentID(rawValue: id.rawValue) else {
            preconditionFailure("A listing's identifier takes 1 to 128 bytes of UTF-8, as a ContentID does.")
        }
        return .item(id, owner: owner)
    }
}

extension Listing {
    /// A listing's identifier, as the backend names it: 1 to 128 bytes of UTF-8, compared as it is and never shown.
    public struct ID: TextIdentifier, RawRepresentable, Sendable, Hashable, Codable, CodingKeyRepresentable,
        CustomStringConvertible {
        /// The backend's text for the listing.
        public let rawValue: String

        /// Creates a listing's identifier from the backend's text; nil for empty text or text over 128 bytes.
        public init?(rawValue: String) {
            guard IdentifierLimits.wire.admits(rawValue) else { return nil }
            self.rawValue = rawValue
        }
    }

    /// Where a listing is in its life.
    public enum State: String, Sendable, Hashable, Codable, CaseIterable {
        /// Written but never submitted.
        case draft
        /// Submitted, and waiting for the marketplace to approve it.
        case inReview
        /// Shown to everyone.
        case live
        /// Taken out of the results by its owner for a while.
        case paused
        /// Ended by its owner: sold, let, filled or withdrawn.
        case closed
        /// Out of the results because its time ran out.
        case expired
        /// Turned down by the marketplace before it went live.
        case rejected
        /// Taken down by the marketplace after it went live.
        case removed
    }

    /// A step that takes a listing from one state to another, made by its owner, by the marketplace's moderators or
    /// by time.
    ///
    /// Deleting a listing isn't a move: ``ListingLifecycle/deletableStates`` says when it's allowed.
    public enum Move: String, Sendable, Hashable, Codable, CaseIterable {
        /// The owner sends a draft, or a rejected listing again, to be published.
        case submit
        /// The owner changes what the listing says.
        case edit
        /// The owner takes a live listing out of the results for a while.
        case pause
        /// The owner puts a paused listing back.
        case resume
        /// The owner ends the listing.
        case close
        /// The owner puts an expired listing back for another term.
        case renew
        /// The owner asks the marketplace to look again at its decision.
        case appeal
        /// A moderator lets a listing in review go live.
        case approve
        /// A moderator turns down a listing in review.
        case reject
        /// A moderator takes down a listing that's out.
        case remove
        /// A moderator puts back a listing taken down.
        case reinstate
        /// Time ends a listing's term.
        case expire

        /// Who makes the move.
        public var mover: Mover {
            switch self {
            case .submit, .edit, .pause, .resume, .close, .renew, .appeal: .owner
            case .approve, .reject, .remove, .reinstate: .moderator
            case .expire: .time
            }
        }
    }
}

extension Listing.Move {
    /// Who makes a move.
    public enum Mover: Sendable, Hashable, CaseIterable {
        /// The person who posted the listing.
        case owner
        /// The marketplace's moderators, people or automated checks.
        case moderator
        /// Time, as a listing's term runs out.
        case time
    }
}
