import Foundation
import NamusKitIdentity

/// Everything a ``ContactStore`` holds, as one value: the store changes a copy, saves it, and only then keeps it, so a
/// failed save changes nothing.
struct ContactStoreState: Sendable, Hashable {
    /// The contacts, by ID.
    var contacts: [Fingerprint: Contact] = [:]

    /// The pending requests, newest first, at most one with each person.
    var requests: [ContactRequest] = []

    /// The request messages already handled, each until a copy of it would be refused as expired anyway, so a copy
    /// delivered again changes nothing.
    var handled: [HandledRequest: Date] = [:]

    /// The blocked IDs, oldest first.
    var blocked: [Fingerprint] = []

    /// A request message already handled: who sent it, and its identifier. Identifiers are only unique per sender, so
    /// one person can't use another's to have their request dropped.
    struct HandledRequest: Sendable, Hashable {
        /// Who sent it.
        let sender: Fingerprint
        /// The request message's identifier.
        let messageID: UUID
    }

    /// The pending request with `id`'s person going `direction`, if there is one.
    func pendingRequest(with id: Fingerprint, direction: ContactRequest.Direction) -> ContactRequest? {
        requests.first { $0.id == id && $0.direction == direction }
    }

    /// Whether `id` is blocked.
    func isBlocked(_ id: Fingerprint) -> Bool {
        blocked.contains(id)
    }

    /// Whether the request message `messageID` from `sender` was handled already.
    func hasHandled(_ messageID: UUID, from sender: Fingerprint) -> Bool {
        handled[HandledRequest(sender: sender, messageID: messageID)] != nil
    }

    /// Notes that `message` was handled, until a copy of it would be refused as expired anyway.
    mutating func noteHandled(_ message: MessageContent, lifetime: TimeInterval) {
        let key = HandledRequest(sender: message.sender.fingerprint, messageID: message.requestID)
        handled[key] = message.date.addingTimeInterval(lifetime)
    }

    /// Ends the pending `request` as `resolution`. Every request leaves the pending list through here, so the rules of
    /// ``ContactRequest/canEnd(as:)`` hold for all of them.
    mutating func end(_ request: ContactRequest, as resolution: ContactRequest.Resolution) {
        precondition(request.canEnd(as: resolution), "A \(request.direction) request can't end as \(resolution)")
        requests.removeAll { $0.id == request.id && $0.direction == request.direction }
    }

    /// Makes the person a contact with their latest profile, or updates the contact they are: a contact keeps your
    /// nickname for them and the date they were added, and stays verified once verified.
    @discardableResult
    mutating func addContact(
        _ publicIdentity: PublicIdentity,
        profile: Profile,
        verified: Bool,
        at now: Date
    ) -> Contact {
        let id = publicIdentity.fingerprint
        var contact = contacts[id] ?? Contact(publicIdentity: publicIdentity, dateAdded: now)
        contact.profile = profile
        contact.isVerified = contact.isVerified || verified
        contacts[id] = contact
        return contact
    }

    /// Keeps the newest `maximum` requests from others; the oldest go.
    mutating func trimIncoming(to maximum: Int) {
        var kept = 0
        for request in requests where request.direction == .incoming {
            kept += 1
            if kept > maximum {
                end(request, as: .dropped)
            }
        }
    }

    /// Ends requests that waited `lifetime` by `now`, and forgets handled messages a copy of which would be refused as
    /// expired anyway; then, if more than `maximumHandled` remain, those that would be forgotten first.
    ///
    /// - Returns: Whether anything changed.
    mutating func prune(at now: Date, lifetime: TimeInterval, maximumHandled: Int) -> Bool {
        let before = self
        for request in requests where now >= request.date.addingTimeInterval(lifetime) {
            end(request, as: .expired)
        }
        handled = handled.filter { now < $0.value }
        if handled.count > maximumHandled {
            let kept = handled.sorted { $0.value > $1.value }.prefix(maximumHandled)
            handled = Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
        }
        return self != before
    }

    /// The state as a ``ContactStore/Snapshot``: contacts in the order they were added, requests newest first, and
    /// blocked IDs in the order they were blocked.
    var snapshot: ContactStore.Snapshot {
        ContactStore.Snapshot(
            contacts: contacts.values.sorted { ($0.dateAdded, $0.id) < ($1.dateAdded, $1.id) },
            requests: requests,
            blockedIDs: blocked
        )
    }
}
