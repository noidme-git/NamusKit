import NamusKitContacts
import NamusKitIdentity
import NamusKitModeration
import NamusKitUI

/// What a contact list shows, made from a contact store's snapshot, the people the app's block list blocks, and what
/// only the app knows: who is around, their pictures, and whose keys changed.
///
/// It's value code: the model keeps one, gives it each snapshot, block list and presence, and asks it for what to show
/// whenever any of them, the search or the policy change. What costs most is worked out once and kept: the warning
/// each request carries, once a snapshot, and the contacts' order, once their order or the contacts change, so a
/// search only filters.
struct ContactListContent: Sendable {
    /// What the list shows.
    struct Shown: Sendable, Equatable {
        var sections: [ContactSection] = []
        var receivedRequests: [PersonSummary] = []
        var sentRequests: [PersonSummary] = []
        var blockedPeople: [PersonSummary] = []
        var contactCount = 0
    }

    /// The contacts in one order, and the order they're in.
    private struct Order: Sendable {
        var sorting: ContactListPolicy.Sorting
        /// The identifier of the locale they were sorted in, which follows the device's language when the policy's
        /// locale does.
        var localeIdentifier: String
        var contacts: [Contact]
    }

    /// The store's contents, as last given.
    private(set) var snapshot = ContactStore.Snapshot()
    /// The people the app's block list blocks, as last given, in the order they were blocked.
    private(set) var blockedIDs: [Fingerprint] = []
    /// Who is around, by the app's word; anyone missing is ``NamusKitUI/Presence/hidden``.
    private(set) var presence: [Fingerprint: Presence] = [:]
    /// The warning each received request carries, by its sender's fingerprint; nobody's missing has none.
    private var requestNotices: [Fingerprint: SafetyNotice] = [:]
    /// The contacts in the order they were last sorted in; nil until they're sorted, and once they change.
    private var order: Order?

    /// Takes the store's contents now, and works out the warning each received request carries.
    ///
    /// - Returns: Whether they differ from those it had.
    mutating func setSnapshot(_ snapshot: ContactStore.Snapshot) -> Bool {
        guard snapshot != self.snapshot else { return false }
        let contactsChanged = snapshot.contacts != self.snapshot.contacts
        if contactsChanged {
            order = nil
        }
        if contactsChanged || snapshot.requests != self.snapshot.requests {
            let lookalikes = LookalikeCheck(contacts: snapshot.contacts)
            requestNotices = [:]
            for request in snapshot.requests where request.direction == .incoming {
                requestNotices[request.id] = lookalikes.notice(for: request.profile.name, from: request.id)
            }
        }
        self.snapshot = snapshot
        return true
    }

    /// Takes the people the app's block list blocks now.
    ///
    /// - Returns: Whether they differ from those it had.
    mutating func setBlocks(_ blocks: BlockList.Snapshot) -> Bool {
        let blockedIDs = blocks.blockedFingerprints
        guard blockedIDs != self.blockedIDs else { return false }
        self.blockedIDs = blockedIDs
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

    /// What the list shows under `policy`, filtered by `searchText`, with each person's picture from `image` and a
    /// warning on each unverified contact whose keys `hasNewKeys` says changed.
    mutating func shown(
        policy: ContactListPolicy,
        searchText: String,
        image: (Fingerprint) -> ImageReference?,
        hasNewKeys: (Fingerprint) -> Bool
    ) -> Shown {
        let ordering = ContactOrdering(policy: policy)
        let sorted = ordered(by: ordering)
        let presence = self.presence
        let query = ordering.query(from: searchText)
        let isShown = { (person: PersonSummary) in query.map { ordering.matches(person, query: $0) } ?? true }
        let blocked = Set(blockedIDs)
        func summary(of contact: Contact) -> PersonSummary {
            PersonSummary(
                contact,
                isBlocked: blocked.contains(contact.id),
                image: image(contact.id),
                presence: presence[contact.id] ?? .hidden,
                notice: SafetyNotice(keysOf: contact, changed: hasNewKeys(contact.id))
            )
        }

        var shown = Shown()
        var matching: [(contact: Contact, person: PersonSummary)] = []
        for contact in sorted where policy.showsBlockedContacts || !blocked.contains(contact.id) {
            shown.contactCount += 1
            let person = summary(of: contact)
            if isShown(person) {
                matching.append((contact, person))
            }
        }
        shown.sections = ordering.sections(of: matching)
        for request in snapshot.requests {
            let person = PersonSummary(
                request,
                isBlocked: blocked.contains(request.id),
                image: image(request.id),
                presence: presence[request.id] ?? .hidden,
                notice: request.direction == .incoming ? requestNotices[request.id] : nil
            )
            guard isShown(person) else { continue }
            switch request.direction {
            case .incoming: shown.receivedRequests.append(person)
            case .outgoing: shown.sentRequests.append(person)
            }
        }
        let contacts = Dictionary(snapshot.contacts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        shown.blockedPeople = blockedIDs.compactMap { id in
            let person = contacts[id].map { summary(of: $0) }
                ?? PersonSummary(stranger: id, isBlocked: true, image: image(id), presence: presence[id] ?? .hidden)
            return isShown(person) ? person : nil
        }
        return shown
    }

    /// The contacts in `ordering`'s order: as last sorted, unless the contacts or the order changed since.
    private mutating func ordered(by ordering: ContactOrdering) -> [Contact] {
        let sorting = ordering.policy.sorting
        let localeIdentifier = ordering.policy.locale.identifier
        if let order, order.sorting == sorting, order.localeIdentifier == localeIdentifier {
            return order.contacts
        }
        let contacts = ordering.sorted(snapshot.contacts)
        order = Order(sorting: sorting, localeIdentifier: localeIdentifier, contacts: contacts)
        return contacts
    }
}
