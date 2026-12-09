import NamusKitContacts
import NamusKitIdentity
import NamusKitUI

/// What a contact list shows, made from a contact store's snapshot and what only the app knows: who is around and
/// their pictures.
///
/// It's value code: the model keeps one, gives it each snapshot and presence, and asks it for what to show whenever
/// any of them, the search or the policy change.
struct ContactListContent: Sendable {
    /// What the list shows.
    struct Shown: Sendable, Equatable {
        var sections: [ContactSection] = []
        var sectionIndex: [String] = []
        var receivedRequests: [PersonSummary] = []
        var sentRequests: [PersonSummary] = []
        var blockedPeople: [PersonSummary] = []
        var contactCount = 0
    }

    /// The store's contents, as last given.
    private(set) var snapshot = ContactStore.Snapshot()
    /// Who is around, by the app's word; anyone missing is ``NamusKitUI/Presence/hidden``.
    private(set) var presence: [Fingerprint: Presence] = [:]
    /// The contacts' names, ready to compare with requests'.
    private var lookalikes = LookalikeCheck(contacts: [])

    /// Takes the store's contents now.
    ///
    /// - Returns: Whether they differ from those it had.
    mutating func setSnapshot(_ snapshot: ContactStore.Snapshot) -> Bool {
        guard snapshot != self.snapshot else { return false }
        if snapshot.contacts != self.snapshot.contacts {
            lookalikes = LookalikeCheck(contacts: snapshot.contacts)
        }
        self.snapshot = snapshot
        return true
    }

    /// Takes whether `id`'s person is around.
    ///
    /// - Returns: Whether it differs from what it had.
    mutating func setPresence(_ presence: Presence, for id: Fingerprint) -> Bool {
        let stored: Presence? = presence == .hidden ? nil : presence
        guard self.presence[id] != stored else { return false }
        self.presence[id] = stored
        return true
    }

    /// The pending request with `id`'s person going `direction`, if there's one.
    func request(with id: Fingerprint, direction: ContactRequest.Direction) -> ContactRequest? {
        snapshot.requests.first { $0.id == id && $0.direction == direction }
    }

    /// What the list shows under `policy`, filtered by `searchText`, with each person's picture from `image`.
    func shown(
        policy: ContactListPolicy,
        searchText: String,
        image: (Fingerprint) -> ImageReference?
    ) -> Shown {
        let ordering = ContactOrdering(policy: policy)
        let query = ContactOrdering.query(from: searchText)
        let isShown = { (person: PersonSummary) in query.map { ordering.matches(person, query: $0) } ?? true }
        let blocked = Set(snapshot.blockedIDs)

        let listed = snapshot.contacts.filter { policy.showsBlockedContacts || !blocked.contains($0.id) }
        let summaries = Dictionary(
            listed.map { contact in
                (contact.id, summary(of: contact, isBlocked: blocked.contains(contact.id), image: image))
            },
            uniquingKeysWith: { first, _ in first }
        )
        let matching = listed.filter { summaries[$0.id].map(isShown) ?? false }
        let sections = ordering.sections(of: matching) { summaries[$0.id] ?? PersonSummary($0) }

        var shown = Shown()
        shown.sections = sections
        shown.sectionIndex = policy.grouping == .initial ? sections.map(\.title) : []
        shown.contactCount = listed.count
        for request in snapshot.requests {
            let isIncoming = request.direction == .incoming
            let person = PersonSummary(
                request,
                isBlocked: blocked.contains(request.id),
                image: image(request.id),
                presence: presence[request.id] ?? .hidden,
                notice: isIncoming ? lookalikes.notice(for: request.profile.name, from: request.id) : nil
            )
            guard isShown(person) else { continue }
            if isIncoming {
                shown.receivedRequests.append(person)
            } else {
                shown.sentRequests.append(person)
            }
        }
        let contacts = Dictionary(snapshot.contacts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        shown.blockedPeople = snapshot.blockedIDs.compactMap { id in
            let person = contacts[id].map { summary(of: $0, isBlocked: true, image: image) }
                ?? PersonSummary(stranger: id, isBlocked: true, image: image(id), presence: presence[id] ?? .hidden)
            return isShown(person) ? person : nil
        }
        return shown
    }

    /// How a row shows `contact`.
    private func summary(
        of contact: Contact,
        isBlocked: Bool,
        image: (Fingerprint) -> ImageReference?
    ) -> PersonSummary {
        PersonSummary(
            contact,
            isBlocked: isBlocked,
            image: image(contact.id),
            presence: presence[contact.id] ?? .hidden
        )
    }
}
