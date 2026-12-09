import NamusKitContacts
import NamusKitIdentity
import NamusKitUI
import SwiftUI

/// A warning about someone who may not be who they seem, in words ready for NamusKitUI's `Banner`.
///
/// Keys can't change in place: someone with new keys, after a new device or a reinstall, is a new identity, just as
/// someone passing for them would be. So a people screen warns in two cases:
///
/// - ``Reason/looksLikeContact``: someone new gave a name like one of the person's contacts'. The screens make this
///   notice themselves, for requests and invites.
/// - ``Reason/keysChanged``: the app learned that a contact's keys replaced ones it knew, such as from a signed
///   announcement; it tells the list and the profile alike through their `hasNewKeys`. Verifying the contact, by
///   comparing safety numbers again, clears it.
///
/// ```swift
/// if let notice = person.notice {
///     Banner(notice.title, message: notice.message, systemImage: notice.systemImage, tone: notice.tone)
/// }
/// ```
///
/// The words are the kit's own, from its String Catalog, and name the contact inside Unicode isolates, so a name in
/// any script can't reorder the sentence around it.
public struct SafetyNotice: Sendable, Hashable {
    /// Why a screen warns.
    public enum Reason: Sendable, Hashable, CaseIterable {
        /// Someone new gave a name like the contact's, with other keys: maybe that contact on a new device, maybe
        /// someone passing for them.
        case looksLikeContact
        /// The contact's keys changed: what the person checked about them no longer holds until they compare safety
        /// numbers again.
        case keysChanged
    }

    /// Why the screen warns.
    public var reason: Reason
    /// The contact the warning is about: the one the name looks like, or the one whose keys changed.
    public var contactID: Fingerprint
    /// That contact's name, as their contact shows it.
    public var contactName: String

    /// Creates a notice.
    ///
    /// - Parameters:
    ///   - reason: Why the screen warns.
    ///   - contactID: The contact the warning is about.
    ///   - contactName: That contact's name, as their contact shows it.
    public init(reason: Reason, contactID: Fingerprint, contactName: String) {
        self.reason = reason
        self.contactID = contactID
        self.contactName = contactName
    }

    /// The warning that `contact`'s keys changed, while the app says they `changed` and the person hasn't verified
    /// the new ones; nil otherwise.
    init?(keysOf contact: Contact, changed: Bool) {
        guard changed, !contact.isVerified else { return nil }
        self.init(reason: .keysChanged, contactID: contact.id, contactName: contact.displayName)
    }

    /// What happened, in a few words: "Not the Ada in your contacts", or "Ada's keys changed".
    public var title: Text {
        switch reason {
        case .looksLikeContact: Words.looksLikeContactTitle(Words.isolated(contactName))
        case .keysChanged: Words.keysChangedTitle(Words.isolated(contactName))
        }
    }

    /// What it means and what to do, under the title.
    public var message: Text {
        switch reason {
        case .looksLikeContact: Words.looksLikeContactMessage(Words.isolated(contactName))
        case .keysChanged: Words.keysChangedMessage
        }
    }

    /// The SF Symbol before the words.
    public var systemImage: String {
        switch reason {
        case .looksLikeContact: "exclamationmark.triangle.fill"
        case .keysChanged: "key.fill"
        }
    }

    /// The banner's tone: a warning, for both reasons.
    public var tone: Tone {
        .warning
    }
}
