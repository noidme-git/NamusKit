import Foundation
import NamusKitIdentity

// The rules of requests, as changes to a store's state. They decide everything but the sealed replies, which the store
// makes from what they return, so they're pure and the store's I/O stays apart from them.
//
// Every message is applied once: a copy of one already applied, or one sent before what a contact's profile came
// from, changes nothing. An acceptance makes a contact only if it names a request this store sent and nobody has
// answered yet, so a copy of an old acceptance can't bring back a contact you removed.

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

    /// Applies `message`, which someone other than `ownIdentity` sent; one from someone `isBlocked` says the person
    /// blocks is ignored.
    mutating func apply(
        _ message: MessageContent,
        ownIdentity: PublicIdentity,
        at now: Date,
        limits: ContactStore.Limits,
        isBlocked: (Fingerprint) -> Bool
    ) -> Received {
        guard !isBlocked(message.sender.fingerprint) else { return .ignored(.blocked) }
        // The copy's send date is never before the message's own date, so this bounds both.
        guard message.sendDate <= now.addingTimeInterval(limits.clockSkew) else { return .ignored(.postdated) }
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
            end(waiting)
        }
        let messageDate = RecordValue.truncated(now)
        let request = ContactRequest(
            direction: .outgoing,
            publicIdentity: publicIdentity,
            profile: knownProfile,
            date: now,
            invite: invite,
            messageID: UUID(),
            messageDate: messageDate,
            sendDate: messageDate,
            verifiesContact: inPerson
        )
        requests.insert(request, at: 0)
        noteSent(request)
        return .requestWaiting(request)
    }

    /// Accepts `request`, which someone sent you: they become a contact, verified if `verified` is true.
    mutating func accept(_ request: ContactRequest, verified: Bool, at now: Date) -> Contact {
        end(request)
        markAnswered(request.id)
        return addContact(
            request.publicIdentity,
            profile: request.profile,
            sentAt: request.sendDate,
            verified: verified,
            at: now
        )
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
        // A contact who asks has lost your acceptance, or removed you. Sending the request again is how they ask
        // once an acceptance was lost, so answer each newer copy; one sent before their profile came is old news.
        if contacts[sender] != nil {
            guard profileDates[sender].map({ message.sendDate > $0 }) ?? true else { return .ignored(.duplicate) }
            noteHandled(message, limits: limits)
            let contact = makeContact(message, settling: waiting, at: now)
            return .contactAskedAgain(contact, acceptingRequest: message.requestID)
        }
        guard !hasHandled(message, limits: limits) else { return .ignored(.duplicate) }
        noteHandled(message, limits: limits)
        // Each of you asked the other, so you both want this: you're contacts. A reply goes in case yours was lost.
        if let waiting {
            let contact = makeContact(message, settling: waiting, at: now)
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
        guard !hasHandled(message, limits: limits) else { return .ignored(.duplicate) }
        let sentRequest = sent[MessageKey(person: sender, kind: .request, requestID: message.requestID)]
        // Only an acceptance of a request you sent is remembered: applying any other again changes nothing more.
        if sentRequest != nil {
            noteHandled(message, limits: limits)
        }
        let waiting = pendingRequest(with: sender, direction: .outgoing)
        if contacts[sender] != nil {
            // Contacts already: settle a request you sent them again, and keep their profile if it's newer.
            makeContact(message, settling: waiting, at: now)
            return .ignored(.duplicate)
        }
        guard let sentRequest else { return .ignored(.unknownRequest) }
        // Answered already: they became a contact once, and you may have removed them since.
        guard !sentRequest.isAnswered else { return .ignored(.duplicate) }
        if let waiting {
            return .contactAdded(makeContact(message, settling: waiting, at: now), acceptingRequest: nil)
        }
        // No request of yours waits for this answer: you took it back, or it expired. They want to be contacts all the
        // same, so it waits for your answer as their request.
        return addIncomingRequest(message, invite: nil, at: now, limits: limits)
    }

    /// Makes `message`'s sender a contact, or updates the contact they are, and settles `waiting`, your request to
    /// them, if there's one: its contact is verified if it was made in person.
    @discardableResult
    private mutating func makeContact(
        _ message: MessageContent,
        settling waiting: ContactRequest?,
        at now: Date
    ) -> Contact {
        if let waiting {
            end(waiting)
        }
        markAnswered(message.sender.fingerprint)
        return addContact(
            message.sender,
            profile: message.profile,
            sentAt: message.sendDate,
            verified: waiting?.verifiesContact ?? false,
            at: now
        )
    }

    /// Adds a request from someone who isn't a contact, and whom you aren't asking, to the requests waiting for you.
    private mutating func addIncomingRequest(
        _ message: MessageContent,
        invite: Invite?,
        at now: Date,
        limits: ContactStore.Limits
    ) -> Received {
        var invite = invite
        if let waiting = pendingRequest(with: message.sender.fingerprint, direction: .incoming) {
            // A request older than the one waiting, arriving late, changes nothing.
            guard waiting.messageDate <= message.date else { return .ignored(.duplicate) }
            end(waiting)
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
            messageDate: message.date,
            sendDate: message.sendDate,
            verifiesContact: false
        )
        requests.insert(request, at: 0)
        trimIncoming(to: limits.maximumIncomingRequests)
        return .requestReceived(request)
    }
}

extension ContactStore.Limits {
    /// How long requests last, in seconds.
    var lifetime: TimeInterval {
        Self.seconds(requestLifetime)
    }

    /// How far ahead of this device's clock a message may be dated, in seconds.
    var clockSkew: TimeInterval {
        Self.seconds(maximumClockSkew)
    }

    /// The most handled messages, and the most sent requests, remembered at once, so a flood of them can't grow the
    /// file without end.
    var maximumRememberedMessages: Int {
        max(1_000, 10 * maximumIncomingRequests)
    }

    private static func seconds(_ duration: Duration) -> TimeInterval {
        TimeInterval(duration.components.seconds) + TimeInterval(duration.components.attoseconds) / 1e18
    }
}
