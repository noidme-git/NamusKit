import Foundation
import NamusKitIdentity

// The rules of requests, as changes to a store's state. They decide everything but the sealed replies, which the store
// makes from what they return, so they're pure and the store's I/O stays apart from them.

extension ContactStoreState {
    /// What applying a received message did, before any reply is sealed.
    enum Received: Sendable, Hashable {
        /// A request from someone waits for an answer.
        case requestReceived(ContactRequest)
        /// Someone became a contact; a reply accepts `acceptingRequest`, when there's one.
        case contactAdded(Contact, acceptingRequest: UUID?)
        /// A contact asked again; a reply accepts `acceptingRequest`.
        case contactAskedAgain(Contact, acceptingRequest: UUID)
        /// Nothing waits for an answer.
        case ignored(ContactStore.IgnoreReason)
    }

    /// What asking someone did.
    enum Asked: Sendable, Hashable {
        /// They'd asked first: their request `requestID` is accepted, and they're a contact.
        case accepted(Contact, requestID: UUID)
        /// A request of yours waits for their answer: new, or the one that was waiting.
        case requestWaiting(ContactRequest)
    }

    /// Applies `message`, which someone other than `ownIdentity` sent.
    mutating func apply(
        _ message: MessageContent,
        ownIdentity: PublicIdentity,
        at now: Date,
        limits: ContactStore.Limits
    ) -> Received {
        guard !isBlocked(message.sender.fingerprint) else { return .ignored(.blocked) }
        guard now < message.date.addingTimeInterval(limits.lifetime) else { return .ignored(.expired) }
        switch message.kind {
        case .request:
            return applyRequest(message, ownIdentity: ownIdentity, at: now, limits: limits)
        case .acceptance:
            return applyAcceptance(message, at: now, limits: limits)
        }
    }

    /// Asks `publicIdentity`'s person, accepts the request they sent, or keeps the request you sent them.
    ///
    /// Asking again with an invite the waiting request didn't carry makes a new request that replaces it, so their
    /// store sees the invite; scanning their invite in person makes the waiting request's contact verified.
    mutating func ask(
        _ publicIdentity: PublicIdentity,
        knownProfile: Profile,
        invite: Invite?,
        inPerson: Bool,
        at now: Date
    ) -> Asked {
        let id = publicIdentity.fingerprint
        if let incoming = pendingRequest(with: id, direction: .incoming) {
            return .accepted(accept(incoming, verified: inPerson, at: now), requestID: incoming.messageID)
        }
        if let waiting = pendingRequest(with: id, direction: .outgoing) {
            if invite == nil || invite?.id == waiting.invite?.id {
                guard inPerson, !waiting.verifiesContact else { return .requestWaiting(waiting) }
                let verifying = waiting.makingVerifiedContact()
                requests = requests.map { $0 == waiting ? verifying : $0 }
                return .requestWaiting(verifying)
            }
            end(waiting, as: .replaced)
        }
        let request = ContactRequest(
            direction: .outgoing,
            publicIdentity: publicIdentity,
            profile: knownProfile,
            date: now,
            invite: invite,
            messageID: UUID(),
            sentDate: RecordValue.truncated(now),
            verifiesContact: inPerson
        )
        requests.insert(request, at: 0)
        return .requestWaiting(request)
    }

    /// Accepts `request`, which someone sent you: they become a contact, verified if `verified` is true.
    mutating func accept(_ request: ContactRequest, verified: Bool, at now: Date) -> Contact {
        end(request, as: .accepted)
        return addContact(request.publicIdentity, profile: request.profile, verified: verified, at: now)
    }

    /// Applies a request.
    private mutating func applyRequest(
        _ message: MessageContent,
        ownIdentity: PublicIdentity,
        at now: Date,
        limits: ContactStore.Limits
    ) -> Received {
        let sender = message.sender.fingerprint
        let waiting = pendingRequest(with: sender, direction: .outgoing)
        // A contact who asks has lost your acceptance, or removed you: answer every time, as sending the same request
        // again is how they ask once an acceptance was lost.
        if contacts[sender] != nil {
            if let waiting {
                end(waiting, as: .accepted)
            }
            let contact = addContact(
                message.sender,
                profile: message.profile,
                verified: waiting?.verifiesContact ?? false,
                at: now
            )
            noteHandled(message, lifetime: limits.lifetime)
            return .contactAskedAgain(contact, acceptingRequest: message.requestID)
        }
        guard !hasHandled(message.requestID, from: sender) else { return .ignored(.duplicate) }
        // Each of you asked the other, so you both want this: you're contacts. A reply goes in case yours was lost.
        if let waiting {
            end(waiting, as: .accepted)
            let contact = addContact(
                message.sender,
                profile: message.profile,
                verified: waiting.verifiesContact,
                at: now
            )
            noteHandled(message, lifetime: limits.lifetime)
            return .contactAdded(contact, acceptingRequest: message.requestID)
        }
        let invite = message.invite.flatMap { invite in
            invite.publicIdentity == ownIdentity && !invite.isExpired(at: now) ? invite : nil
        }
        return addIncomingRequest(message, invite: invite, at: now, limits: limits)
    }

    /// Applies an acceptance.
    private mutating func applyAcceptance(
        _ message: MessageContent,
        at now: Date,
        limits: ContactStore.Limits
    ) -> Received {
        let sender = message.sender.fingerprint
        let waiting = pendingRequest(with: sender, direction: .outgoing)
        if contacts[sender] != nil {
            // Contacts already: keep their latest profile, and settle a request you sent them again.
            if let waiting {
                end(waiting, as: .accepted)
            }
            addContact(message.sender, profile: message.profile, verified: waiting?.verifiesContact ?? false, at: now)
            return .ignored(.duplicate)
        }
        if let waiting {
            end(waiting, as: .accepted)
            let contact = addContact(
                message.sender,
                profile: message.profile,
                verified: waiting.verifiesContact,
                at: now
            )
            return .contactAdded(contact, acceptingRequest: nil)
        }
        // No request of yours waits for this answer: you took it back, or it expired. They want to be contacts all the
        // same, so it waits for your answer as their request.
        guard !hasHandled(message.requestID, from: sender) else { return .ignored(.duplicate) }
        return addIncomingRequest(message, invite: nil, at: now, limits: limits)
    }

    /// Adds a request from someone who isn't a contact, and whom you aren't asking, to the requests waiting for you.
    private mutating func addIncomingRequest(
        _ message: MessageContent,
        invite: Invite?,
        at now: Date,
        limits: ContactStore.Limits
    ) -> Received {
        noteHandled(message, lifetime: limits.lifetime)
        var invite = invite
        if let waiting = pendingRequest(with: message.sender.fingerprint, direction: .incoming) {
            // A request older than the one waiting, arriving late, changes nothing but being noted.
            guard waiting.sentDate <= message.date else { return .ignored(.duplicate) }
            end(waiting, as: .replaced)
            // Whoever came with one of your invites has still seen it.
            if invite == nil, let earlier = waiting.invite, !earlier.isExpired(at: now) {
                invite = earlier
            }
        }
        let request = ContactRequest(
            direction: .incoming,
            publicIdentity: message.sender,
            profile: message.profile,
            date: now,
            invite: invite,
            messageID: message.requestID,
            sentDate: message.date,
            verifiesContact: false
        )
        requests.insert(request, at: 0)
        trimIncoming(to: limits.maximumIncomingRequests)
        return .requestReceived(request)
    }
}

extension ContactRequest {
    /// The same request, its contact verified once made.
    func makingVerifiedContact() -> ContactRequest {
        ContactRequest(
            direction: direction,
            publicIdentity: publicIdentity,
            profile: profile,
            date: date,
            invite: invite,
            messageID: messageID,
            sentDate: sentDate,
            verifiesContact: true
        )
    }
}

extension ContactStore.Limits {
    /// How long requests last, in seconds.
    var lifetime: TimeInterval {
        TimeInterval(requestLifetime.components.seconds) + TimeInterval(requestLifetime.components.attoseconds) / 1e18
    }

    /// The most handled request messages remembered at once, so a flood of them can't grow the file without end.
    var maximumHandledRequests: Int {
        max(1_000, 10 * maximumIncomingRequests)
    }
}
