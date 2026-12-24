import Foundation
import NamusKitChatUI
import NamusKitListings

/// How a conversation's subject names the listing it's about: the text a
/// ``NamusKitChatUI/ConversationRecord/Subject`` holds for a listing's identifier, and the identifier that text gives
/// back.
///
/// Both phones of a conversation must use the same form, so it's the app's choice, made once:
///
/// - ``identifier``, the default, is the listing's identifier as it is. A backend that names a listing by its event
///   address, as NamusKitListingsNostr does, sends the address.
/// - ``prefixed(_:)`` marks the listings' subjects, for an app whose conversations are about other things too, such as
///   orders: no other subject names a listing.
/// - An app with a form of its own gives both directions to ``init(subject:listingID:)``.
///
/// ```swift
/// let form = ListingSubjectForm.prefixed("listing:")
/// let subject = ConversationRecord.Subject(listing.id, form: form)   // "listing:bike-1"
/// let id = record.subject.flatMap { Listing.ID($0, form: form) }
/// ```
///
/// Pure value code: it writes nothing to the log.
public struct ListingSubjectForm: Sendable {
    /// The subject's text for a listing's identifier.
    let subject: @Sendable (Listing.ID) -> String
    /// The listing's identifier a subject's text names; nil for text that names no listing.
    let listingID: @Sendable (String) -> Listing.ID?

    /// Creates a form from its two directions, which must agree: the identifier `subject` writes is the one
    /// `listingID` reads back.
    ///
    /// - Parameters:
    ///   - subject: The subject's text for a listing's identifier.
    ///   - listingID: The listing's identifier a subject's text names; nil for text that names no listing.
    public init(
        subject: @escaping @Sendable (Listing.ID) -> String,
        listingID: @escaping @Sendable (String) -> Listing.ID?
    ) {
        self.subject = subject
        self.listingID = listingID
    }

    /// The listing's identifier as it is.
    public static let identifier = ListingSubjectForm(subject: \.rawValue, listingID: Listing.ID.init(rawValue:))

    /// The listing's identifier after `prefix`, such as "listing:bike-1"; a subject without the prefix names no
    /// listing.
    ///
    /// - Parameter prefix: The text before each listing's identifier.
    public static func prefixed(_ prefix: String) -> ListingSubjectForm {
        ListingSubjectForm(
            subject: { id in prefix + id.rawValue },
            listingID: { text in
                guard text.hasPrefix(prefix) else { return nil }
                return Listing.ID(rawValue: String(text.dropFirst(prefix.count)))
            }
        )
    }
}

extension ConversationRecord.Subject {
    /// The subject of a conversation about the listing `id`, in `form`; nil when the form's text doesn't fit a
    /// subject's 128 bytes of UTF-8.
    ///
    /// ```swift
    /// let subject = ConversationRecord.Subject(id)
    /// let chat = ConversationRecord(id: chatID, kind: .direct, person: seller, subject: subject)
    /// ```
    ///
    /// Pure value code: it writes nothing to the log.
    ///
    /// - Parameters:
    ///   - id: The listing.
    ///   - form: How a subject names a listing; its identifier as it is by default.
    public init?(_ id: Listing.ID, form: ListingSubjectForm = .identifier) {
        self.init(rawValue: form.subject(id))
    }
}

extension Listing.ID {
    /// The listing a conversation's `subject` names, in `form`; nil when it names none.
    ///
    /// Pure value code: it writes nothing to the log.
    ///
    /// - Parameters:
    ///   - subject: What the conversation is about.
    ///   - form: How a subject names a listing; its identifier as it is by default.
    public init?(_ subject: ConversationRecord.Subject, form: ListingSubjectForm = .identifier) {
        guard let id = form.listingID(subject.rawValue) else { return nil }
        self = id
    }
}
