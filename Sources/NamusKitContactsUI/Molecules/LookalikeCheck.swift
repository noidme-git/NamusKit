import NamusKitContacts
import NamusKitIdentity

/// Finds the contact someone new looks like by name, to warn that they may be passing for them: the
/// ``SafetyNotice/Reason/looksLikeContact`` notice requests and invites show.
///
/// Each contact is compared by both their names: the nickname the person gave them and the name they gave themselves.
/// Of several contacts alike, the closest is named (see ``LookalikeName/Closeness``), then the first by their names'
/// characters, ignoring case, then by fingerprint, so the same contact is named every time, on every device, whatever
/// its language. Someone with a contact's own keys is that contact,
/// never a look-alike of them.
///
/// Making a check prepares every contact's names, the slow part, so a screen makes one for each snapshot of its
/// contacts and asks it about every request.
struct LookalikeCheck: Sendable {
    /// A contact with their names ready to compare.
    private struct Candidate: Sendable {
        let contact: Contact
        let names: [LookalikeName]
    }

    private let candidates: [Candidate]

    /// Prepares the names of `contacts`.
    init(contacts: [Contact]) {
        candidates = contacts
            .sorted { lhs, rhs in
                let order = lhs.displayName.compare(rhs.displayName, options: .caseInsensitive, range: nil, locale: nil)
                return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
            }
            .map { contact in
                let names = [contact.nickname, contact.profile.name].compactMap(\.self)
                return Candidate(contact: contact, names: names.map(LookalikeName.init))
            }
    }

    /// The contact whose names `name` looks like, for the identity `id`; nil when it looks like none of them, has no
    /// letter or digit, or `id` is one of theirs.
    func contact(resembling name: String?, from id: Fingerprint) -> Contact? {
        guard let name else { return nil }
        let theirs = LookalikeName(name)
        var best: (contact: Contact, closeness: LookalikeName.Closeness)?
        for candidate in candidates where candidate.contact.id != id {
            guard let closeness = candidate.names.compactMap(theirs.closeness(to:)).min() else { continue }
            if best.map({ closeness < $0.closeness }) ?? true {
                best = (candidate.contact, closeness)
            }
        }
        return best?.contact
    }

    /// The warning for someone new with `name` and the identity `id`: that they look like a contact; nil when they
    /// don't.
    func notice(for name: String?, from id: Fingerprint) -> SafetyNotice? {
        contact(resembling: name, from: id).map { contact in
            SafetyNotice(reason: .looksLikeContact, contactID: contact.id, contactName: contact.displayName)
        }
    }
}
