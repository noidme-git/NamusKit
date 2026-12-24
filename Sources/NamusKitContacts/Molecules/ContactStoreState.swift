import Foundation
import NamusKitIdentity

/// Everything a ``ContactStore`` holds, as one value: the store changes a copy, saves it, and only then keeps it, so a
/// failed save changes nothing.
struct ContactStoreState: Sendable, Hashable {
    /// The contacts, by ID.
    var contacts: [Fingerprint: Contact] = [:]

    /// For each contact whose profile came in a message, when that message was sent, by its sender's clock: a copy
    /// sent earlier is older news, and changes nothing.
    var profileDates: [Fingerprint: Date] = [:]

    /// The pending requests, newest first, at most one with each person.
    var requests: [ContactRequest] = []

    /// The newest request applied from each person, until a copy of it would be refused as expired anyway: a copy of
    /// it, or a request they dated earlier, changes nothing. One for each person, so one sender's requests can't push
    /// out what's remembered of anyone else's.
    var handledRequests: [Fingerprint: HandledRequest] = [:]

    /// The acceptances applied of requests this store sent, each until a copy of it would be refused as expired
    /// anyway, so a copy delivered again changes nothing. Only acceptances of requests in ``sent`` are remembered, so
    /// made-up ones can't fill it.
    var handledAcceptances: [MessageKey: Date] = [:]

    /// The requests this store sent, each until an acceptance of it would be refused as expired anyway, so only an
    /// acceptance of one of them, still unanswered, can make a contact.
    var sent: [MessageKey: SentRequest] = [:]

    /// One message, whichever copy of it arrives: the other person, what it is, and the request it asks or answers.
    /// Request identifiers are only unique per sender, so one person can't use another's to have their message dropped.
    struct MessageKey: Sendable, Hashable {
        /// The other person: who sent it, or who it was sent to.
        let person: Fingerprint
        /// What it asks or answers.
        let kind: MessageContent.Kind
        /// The request it asks, or answers.
        let requestID: UUID
    }

    /// The newest request applied from one person.
    struct HandledRequest: Sendable, Hashable {
        /// Its identifier.
        var requestID: UUID
        /// When a copy of it would be refused as expired anyway: a lifetime after it was made.
        var forgetDate: Date
    }

    /// What the store remembers of a request it sent.
    struct SentRequest: Sendable, Hashable {
        /// The date in the request message, by this device's clock.
        var messageDate: Date
        /// Whether it was answered: the person became a contact while or after it waited. An acceptance of an answered
        /// request is old news, even after the contact is removed.
        var isAnswered: Bool
    }

    /// The pending request with `id`'s person going `direction`, if there is one.
    func pendingRequest(with id: Fingerprint, direction: ContactRequest.Direction) -> ContactRequest? {
        requests.first { $0.id == id && $0.direction == direction }
    }

    /// Whether `message` is old news: a copy of an acceptance applied already, or a copy of the newest request applied
    /// from its sender, or a request they dated earlier.
    func hasHandled(_ message: MessageContent, limits: ContactStore.Limits) -> Bool {
        switch message.kind {
        case .request:
            guard let newest = handledRequests[message.sender.fingerprint] else { return false }
            return newest.requestID == message.requestID
                || message.date.addingTimeInterval(limits.lifetime) < newest.forgetDate
        case .acceptance:
            return handledAcceptances[message.key] != nil
        }
    }

    /// Notes that `message` was applied, until a copy of it would be refused as expired anyway: a lifetime after it
    /// was made. Messages dated further ahead than the clock skew are refused, so no entry outlives a lifetime and the
    /// skew from now. A request takes the place of an earlier one from the same person; one dated earlier than theirs
    /// remembered changes nothing.
    mutating func noteHandled(_ message: MessageContent, limits: ContactStore.Limits) {
        let forgetDate = message.date.addingTimeInterval(limits.lifetime)
        switch message.kind {
        case .request:
            let person = message.sender.fingerprint
            if let newest = handledRequests[person], newest.forgetDate > forgetDate { return }
            handledRequests[person] = HandledRequest(requestID: message.requestID, forgetDate: forgetDate)
        case .acceptance:
            handledAcceptances[message.key] = forgetDate
        }
    }

    /// Notes that you sent `request`.
    mutating func noteSent(_ request: ContactRequest) {
        let key = MessageKey(person: request.id, kind: .request, requestID: request.messageID)
        sent[key] = SentRequest(messageDate: request.messageDate, isAnswered: false)
    }

    /// Notes that every request you sent `id`'s person is answered: they're a contact.
    mutating func markAnswered(_ id: Fingerprint) {
        for (key, request) in sent where key.person == id && !request.isAnswered {
            sent[key]?.isAnswered = true
        }
    }

    /// Ends the pending `request`, however it ended: every request leaves the pending list through here.
    mutating func end(_ request: ContactRequest) {
        requests.removeAll { $0.id == request.id && $0.direction == request.direction }
    }

    /// Ends every pending request with `id`'s person.
    mutating func endRequests(with id: Fingerprint) {
        requests.removeAll { $0.id == id }
    }

    /// Ends every pending request, either way, with someone `isBlocked` says the person blocks.
    ///
    /// - Returns: Whether any ended.
    mutating func endRequests(withBlocked isBlocked: (Fingerprint) -> Bool) -> Bool {
        let blocked = requests.filter { isBlocked($0.id) }
        for request in blocked {
            end(request)
        }
        return !blocked.isEmpty
    }

    /// Makes the person a contact, or updates the contact they are: a contact keeps your nickname for them and the
    /// date they were added, stays verified once verified, and takes `profile` only if it was sent, at `sendDate`,
    /// after the profile they have.
    @discardableResult
    mutating func addContact(
        _ publicIdentity: PublicIdentity,
        profile: Profile,
        sentAt sendDate: Date,
        verified: Bool,
        at now: Date
    ) -> Contact {
        let id = publicIdentity.fingerprint
        var contact = contacts[id] ?? Contact(publicIdentity: publicIdentity, dateAdded: now)
        if profileDates[id].map({ sendDate > $0 }) ?? true {
            contact.profile = profile
            profileDates[id] = sendDate
        }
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
                end(request)
            }
        }
    }

    /// Ends requests that waited a lifetime by `now`, and forgets messages and sent requests past their time; then, if
    /// more of either remain than `limits` allows, those that would be forgotten first.
    ///
    /// - Returns: Whether anything changed.
    mutating func prune(at now: Date, limits: ContactStore.Limits) -> Bool {
        let before = self
        for request in requests where now >= request.date.addingTimeInterval(limits.lifetime) {
            end(request)
        }
        let maximum = limits.maximumRememberedMessages
        handledRequests = handledRequests.filter { now < $0.value.forgetDate }.keepingLatest(maximum, by: \.forgetDate)
        handledAcceptances = handledAcceptances.filter { now < $0.value }.keepingLatest(maximum, by: \.self)
        // An acceptance can be made up to two lifetimes after a request (one in transit, one waiting), dated up to the
        // clock skew ahead, and is read up to a lifetime after that.
        let sentLifetime = 3 * limits.lifetime + limits.clockSkew
        sent = sent.filter { now < $0.value.messageDate.addingTimeInterval(sentLifetime) }
            .keepingLatest(maximum, by: \.messageDate)
        profileDates = profileDates.filter { contacts[$0.key] != nil }
        return self != before
    }

    /// The state as a ``ContactStore/Snapshot``: contacts in the order they were added, and requests newest first.
    func snapshot(limits: ContactStore.Limits) -> ContactStore.Snapshot {
        ContactStore.Snapshot(
            contacts: contacts.values.sorted { ($0.dateAdded, $0.id) < ($1.dateAdded, $1.id) },
            requests: requests,
            nextExpirationDate: requests.map { $0.date.addingTimeInterval(limits.lifetime) }.min()
        )
    }
}

extension Dictionary {
    /// The `maximum` entries with the latest dates, all of them when there are no more than that.
    fileprivate func keepingLatest(_ maximum: Int, by date: (Value) -> Date) -> Self {
        guard count > maximum else { return self }
        let kept = sorted { date($0.value) > date($1.value) }.prefix(maximum)
        return Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
    }
}

extension MessageContent {
    /// The message, whichever copy of it this is.
    var key: ContactStoreState.MessageKey {
        ContactStoreState.MessageKey(person: sender.fingerprint, kind: kind, requestID: requestID)
    }
}
