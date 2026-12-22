import NamusKitCalls
import NamusKitContacts
import NamusKitUI

/// A ``ParticipantDirectory`` made from the app's NamusKitContacts contacts: each contact by the handle their calls
/// carry, shown by their contact name.
///
/// Call handles are the app's own: give each contact's, such as an opaque value only this device can map back to
/// them. A contact is named by NamusKitContacts' `PersonName`, the rule every screen kit follows: by their
/// `displayName`, your nickname for them or the name they gave, with an avatar coloured by their fingerprint. Someone
/// who isn't a contact isn't in the directory. An app that knows their keys can name them in a directory of its own,
/// by `PersonName(stranger:)`, as not ``ParticipantSummary/isKnown``, so the name their call carries stays their claim.
///
/// It's a snapshot: make a new one from each of the contact store's updates, and give it to the models.
///
/// ```swift
/// for await snapshot in try await contacts.updates() {
///     let directory = ContactParticipantDirectory(contacts: snapshot.contacts) { contact in
///         CallHandle(handles.handle(for: contact.id))
///     }
///     screen.directory = directory
///     history.directory = directory
/// }
/// ```
public struct ContactParticipantDirectory: ParticipantDirectory {
    private let participants: [CallHandle: ParticipantSummary]

    /// Creates a directory of `contacts`.
    ///
    /// - Parameters:
    ///   - contacts: The contacts, such as a contact store snapshot's.
    ///   - image: Each contact's picture; none by default.
    ///   - handle: The handle each contact's calls carry; nil for a contact who has none. When two contacts give one
    ///     handle, the first keeps it.
    public init(
        contacts: some Sequence<Contact>,
        image: (Contact) -> ImageReference? = { _ in nil },
        handle: (Contact) -> CallHandle?
    ) {
        var participants: [CallHandle: ParticipantSummary] = [:]
        for contact in contacts {
            guard let handle = handle(contact), participants[handle] == nil else { continue }
            participants[handle] = ParticipantSummary(
                name: PersonName(contact).name,
                colorSeed: String(describing: contact.id),
                image: image(contact)
            )
        }
        self.participants = participants
    }

    /// How to show the contact whose calls carry `handle`; nil for anyone who isn't a contact.
    public func participant(for handle: CallHandle) -> ParticipantSummary? {
        participants[handle]
    }
}
