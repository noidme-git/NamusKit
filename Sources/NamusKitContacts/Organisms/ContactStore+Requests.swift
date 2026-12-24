import Foundation
import NamusKitCore
import NamusKitIdentity

// MARK: Requests

extension ContactStore {
    /// Makes a request to become contacts with the person with `publicIdentity`, for you to deliver to them.
    ///
    /// If they've asked you already, this accepts their request instead: they become a contact, and the message is your
    /// acceptance. If you've asked them already, it's that request again, for when it may not have arrived.
    ///
    /// - Parameters:
    ///   - publicIdentity: Who to ask.
    ///   - knownProfile: What you know of them so far, such as the name a group shows for them, to show while the
    ///     request waits. Their acceptance brings their own.
    /// - Returns: The request, or your acceptance, to deliver to them.
    /// - Throws: ``ContactsError/ownIdentity`` for your own identity, or ``ContactsError/blocked`` if you blocked them.
    public func makeRequest(
        to publicIdentity: PublicIdentity,
        knownProfile: Profile = Profile()
    ) throws -> ContactMessage {
        try ask(publicIdentity, knownProfile: knownProfile, invite: nil, inPerson: false)
    }

    /// Makes a request to become contacts with the person whose invite you opened, for you to deliver to them.
    ///
    /// The request carries the invite, so their store tells them it came with one of their invites, and their app may
    /// accept it without asking. Otherwise it works like ``makeRequest(to:knownProfile:)``; asking again with an invite
    /// your waiting request didn't carry makes a new request that replaces it.
    ///
    /// - Parameters:
    ///   - invite: Their invite.
    ///   - inPerson: Whether you scanned the invite from their own screen, in person, which shows the keys are theirs:
    ///     the contact the request makes is verified. False by default.
    /// - Returns: The request, or your acceptance, to deliver to them.
    /// - Throws: ``ContactsError/ownIdentity`` for your own invite, or ``ContactsError/blocked`` if you blocked them.
    public func makeRequest(using invite: Invite, inPerson: Bool = false) throws -> ContactMessage {
        try ask(invite.publicIdentity, knownProfile: invite.profile, invite: invite, inPerson: inPerson)
    }

    /// Accepts the request `id`'s person sent you: they become a contact, and the reply tells them.
    ///
    /// - Returns: The contact, and your acceptance to deliver to them.
    /// - Throws: ``ContactsError/notFound`` if no request from them is waiting.
    public func acceptRequest(from id: Fingerprint) throws -> (contact: Contact, reply: ContactMessage) {
        var state = try state()
        guard let request = state.pendingRequest(with: id, direction: .incoming) else {
            log.warning("Didn't accept a request from \(redacted: id): none is waiting")
            throw ContactsError.notFound
        }
        let now = self.now()
        let reply = try acceptance(of: request.messageID, to: request.publicIdentity, at: now)
        let contact = state.accept(request, verified: false, at: now)
        try commit(state)
        log.info("Accepted the request from \(redacted: id): they're a contact now")
        return (contact, reply)
    }

    /// Declines the request `id`'s person sent you. They aren't told, and a copy of the same request delivered again
    /// changes nothing; a new request from them waits for your answer again. To hear from them no more, block them in
    /// the app's block list, which the store asks.
    ///
    /// - Throws: ``ContactsError/notFound`` if no request from them is waiting.
    public func declineRequest(from id: Fingerprint) throws {
        var state = try state()
        guard let request = state.pendingRequest(with: id, direction: .incoming) else {
            log.warning("Didn't decline a request from \(redacted: id): none is waiting")
            throw ContactsError.notFound
        }
        state.end(request)
        try commit(state)
        log.info("Declined the request from \(redacted: id)")
    }

    /// Takes back the request you sent `id`'s person. Their acceptance, if it comes anyway, waits for your answer as a
    /// request from them.
    ///
    /// - Throws: ``ContactsError/notFound`` if no request to them is waiting.
    public func cancelRequest(to id: Fingerprint) throws {
        var state = try state()
        guard let request = state.pendingRequest(with: id, direction: .outgoing) else {
            log.warning("Didn't take back a request to \(redacted: id): none is waiting")
            throw ContactsError.notFound
        }
        state.end(request)
        try commit(state)
        log.info("Took back the request to \(redacted: id)")
    }

    /// Reads a message another store made for you, and applies it.
    ///
    /// - Parameter data: The ``ContactMessage/data`` that arrived.
    /// - Returns: What the message changed, and the reply to deliver, when there is one.
    /// - Throws: ``ContactsError/authenticationFailed`` if it isn't sealed and signed for you by its sender;
    ///   ``ContactsError/malformedMessage`` if it doesn't parse; ``ContactsError/unsupportedVersion`` if a newer
    ///   version of this kit wrote it; or ``ContactsError/ownIdentity`` if you sent it.
    public func receive(_ data: Data) throws -> ReceivedChange {
        let message: MessageContent
        do {
            message = try MessageContent.open(data, with: identity)
        } catch {
            log.warning("Rejected a message: \(error)")
            throw error
        }
        let sender = message.sender.fingerprint
        guard sender != identity.fingerprint else {
            log.warning("Rejected a message: you sent it")
            throw ContactsError.ownIdentity
        }
        var state = try state()
        let now = self.now()
        let result: ReceivedChange
        let applied = state.apply(
            message,
            ownIdentity: identity.publicIdentity,
            at: now,
            limits: limits,
            isBlocked: isBlocked
        )
        switch applied {
        case .requestReceived(let request):
            result = .requestReceived(request)
        case .contactAdded(let contact, let requestID):
            let reply = try requestID.map { try acceptance(of: $0, to: message.sender, at: now) }
            result = .contactAdded(contact, reply: reply)
        case .contactAskedAgain(let contact, let requestID):
            result = .contactAskedAgain(contact, reply: try acceptance(of: requestID, to: message.sender, at: now))
        case .ignored(let reason):
            result = .ignored(reason)
        }
        try commit(state)
        switch result {
        case .requestReceived:
            log.info("Received a request from \(redacted: sender)")
        case .contactAdded(_, let reply):
            log.info("Added \(redacted: sender) as a contact, replying: \(reply != nil)")
        case .contactAskedAgain:
            log.info("Replied to \(redacted: sender), a contact who asked again")
        case .ignored(let reason):
            log.debug("Ignored a message from \(redacted: sender): \(public: String(describing: reason))")
        }
        return result
    }

    /// Asks `publicIdentity`'s person, accepts the request they sent, or repeats yours; see the `makeRequest` methods.
    private func ask(
        _ publicIdentity: PublicIdentity,
        knownProfile: Profile,
        invite: Invite?,
        inPerson: Bool
    ) throws -> ContactMessage {
        let id = publicIdentity.fingerprint
        guard id != identity.fingerprint else {
            log.warning("Didn't make a request: it's your own identity")
            throw ContactsError.ownIdentity
        }
        var state = try state()
        guard !isBlocked(id) else {
            log.warning("Didn't make a request to \(redacted: id): you blocked them")
            throw ContactsError.blocked
        }
        let now = self.now()
        let message: ContactMessage
        switch state.ask(publicIdentity, knownProfile: knownProfile, invite: invite, inPerson: inPerson, at: now) {
        case .accepted(_, let requestID):
            message = try acceptance(of: requestID, to: publicIdentity, at: now)
            try commit(state)
            log.info("Accepted the request from \(redacted: id) in place of asking: they're a contact now")
        case .requestWaiting(let request):
            let content = MessageContent.copy(of: request, from: identity.publicIdentity, profile: profile, at: now)
            message = try sealed(content, to: publicIdentity)
            try commit(state)
            log.info("Made a request to \(redacted: id), with an invite: \(invite != nil), in person: \(inPerson)")
        }
        return message
    }

    /// Your acceptance of the request `requestID`, for `recipient`, who sent it.
    private func acceptance(of requestID: UUID, to recipient: PublicIdentity, at now: Date) throws -> ContactMessage {
        let content = MessageContent.acceptance(of: requestID, from: identity.publicIdentity, profile: profile, at: now)
        return try sealed(content, to: recipient)
    }

    /// `content` signed by you and sealed to `recipient`.
    private func sealed(_ content: MessageContent, to recipient: PublicIdentity) throws -> ContactMessage {
        do {
            return try content.sealed(by: identity, to: recipient)
        } catch {
            log.error("Couldn't seal a message to \(redacted: recipient.fingerprint): \(error)")
            throw error
        }
    }
}
