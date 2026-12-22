import Foundation
import NamusKitIdentity

extension Messenger {
    // MARK: Conversations

    /// The conversation with `person`, or the thread with them about `subject`, added to the store if it isn't there
    /// yet.
    ///
    /// - Parameters:
    ///   - person: Whom it's with.
    ///   - subject: What it's about, for a messenger that files by subject; nil, the default, for the conversation
    ///     with them about nothing in particular.
    /// - Throws: ``MessagingError/invalidConversation`` for a subject, when the messenger files per person.
    public func conversation(
        with person: PublicIdentity,
        about subject: Conversation.Subject? = nil
    ) async throws -> Conversation {
        let fingerprint = person.fingerprint
        let (conversation, isNew) = try await log.recordingFailure(to: "start the conversation with", fingerprint) {
            guard subject == nil || filing == .perSubject else { throw MessagingError.invalidConversation }
            return try await store.loadOrAdd(Conversation(with: person, about: subject))
        }
        if isNew {
            log.info("Started the conversation with \(redacted: person.fingerprint), about a subject \(subject != nil)")
        }
        return conversation
    }

    /// Accepts the requests of the person a conversation is with: every conversation with them that's a request,
    /// whatever it's about, since a request is about a person. None is a request any more, and the messages that
    /// arrived in them are answered with delivery receipts now, and those read already with read receipts, as the
    /// ``ReceiptPolicy`` allows. Does nothing when none is a request, as for a group's conversation, which never is.
    ///
    /// - Throws: ``MessagingError/conversationNotFound`` when the store holds no such conversation.
    public func acceptRequest(_ id: Conversation.ID) async throws {
        let accepted = try await log.recordingFailure(to: "accept the request in", id) {
            () async throws -> (person: PublicIdentity, incoming: [MessageStore.IncomingIDs])? in
            guard let person = try await requireConversation(id).person else { return nil }
            var incoming: [MessageStore.IncomingIDs] = []
            for request in try await store.loadConversations(with: person.fingerprint) where request.isRequest {
                // Checked again as it's written: another accept may have come while this waited.
                let wasRequest = try await store.updateConversation(request.id) { conversation in
                    defer { conversation.isRequest = false }
                    return conversation.isRequest
                }
                if wasRequest {
                    incoming.append(try await store.loadIncomingMessageIDs(in: request.id))
                }
            }
            return incoming.isEmpty ? nil : (person, incoming)
        }
        guard let (person, incoming) = accepted else {
            log.debug("No conversation with the person of \(redacted: id) is a request: nothing to accept")
            return
        }
        let all = incoming.flatMap(\.all)
        let read = incoming.flatMap(\.read)
        log.info("""
            Accepted the request in \(redacted: id), \(incoming.count) conversations with its person in all: answering \
            \(all.count) messages, \(read.count) read
            """)
        guard !all.isEmpty else { return }
        await sendReceipt(.delivered, for: all.map(\.rawValue), to: person)
        guard !read.isEmpty else { return }
        guard receiptPolicy.sendsReadReceipts else {
            log.debug("Read receipts are off: none sent for the request's messages read")
            return
        }
        await sendReceipt(.read, for: read.map(\.rawValue), to: person)
    }

    /// Removes a conversation and its messages from this device, and takes the messages that haven't reached
    /// everyone out of the outbox. Others keep their copies, and copies that arrive again stay out.
    public func removeConversation(_ id: Conversation.ID) async throws {
        let undeliveredCount = try await log.recordingFailure(to: "remove conversation", id) {
            let undelivered = try await store.loadUndeliveredMessages(in: id)
            for message in undelivered {
                await cancelUndelivered(message)
            }
            try await store.removeConversation(id)
            heldEvents.removeAll(in: id)
            return undelivered.count
        }
        log.info("Removed conversation \(redacted: id), taking \(undeliveredCount) messages out of the outbox")
    }

    /// Removes the message with `key` from this device, and, for one sent from here, takes it out of the outbox for
    /// those it hasn't reached. Others keep their copies; to delete a message for everyone, use ``delete(_:)``.
    public func removeMessage(_ key: Message.Key) async throws {
        let heldCount = try await log.recordingFailure(to: "remove message", key.id) { () async throws -> Int? in
            guard let message = try await store.loadMessage(key) else { return nil }
            await cancelUndelivered(message)
            try await store.removeMessage(message)
            return heldEvents.take(heldChangeWaits(for: key.id, in: key.conversationID)).count
        }
        guard let heldCount else {
            log.debug("Held no message \(redacted: key.id): nothing removed")
            return
        }
        log.info("Removed message \(redacted: key.id) from this device, and \(heldCount) changes held for it")
    }

    /// Removes every message this device took in before `date`, in one conversation or in all of them, as for a
    /// setting that keeps messages for some days, or to clear a conversation; messages sent from here that haven't
    /// reached everyone leave the outbox too.
    ///
    /// It goes by when each message arrived, or was sent from here, its ``Message/receivedDate``: one that arrives
    /// late is kept as long as one that came on time, and one that arrives after `date` is taken in and answered. A
    /// copy of a message removed here stays out when it comes again.
    ///
    /// - Parameters:
    ///   - date: Messages taken in before it are removed.
    ///   - conversationID: The conversation, or nil, the default, for every conversation.
    /// - Returns: How many messages were removed.
    @discardableResult
    public func removeMessages(before date: Date, in conversationID: Conversation.ID? = nil) async throws -> Int {
        let (count, undeliveredCount) = try await log.recordingFailure(to: "remove messages by retention") {
            let undelivered = try await store.loadUndeliveredMessages(in: conversationID, receivedBefore: date)
            for message in undelivered {
                await cancelUndelivered(message)
            }
            let count = try await store.removeMessages(before: date, in: conversationID)
            return (count, undelivered.count)
        }
        log.info("Removed \(count) messages by retention, taking \(undeliveredCount) out of the outbox")
        return count
    }

    // MARK: Filing

    /// The conversation an event from `sender` names: the group's; the thread with them about its subject, when the
    /// messenger files by subject; or the conversation with them.
    func namedConversationID(for event: Event, from sender: Fingerprint) -> Conversation.ID {
        if let group = event.group {
            return .group(group)
        }
        if filing == .perSubject, let subject = event.subject {
            return .about(subject, with: sender)
        }
        return .direct(sender)
    }

    /// The conversation an event from `sender` names, once it's admitted there: a group must hold this device and
    /// admit them.
    ///
    /// - Throws: ``WaitingForGroup`` when the membership doesn't hold the group, or doesn't admit the sender to it;
    ///   ``TurnedDown`` when this device isn't a member, or the messenger takes part in no group.
    func admittedConversationID(
        for event: Event,
        from sender: PublicIdentity
    ) async throws -> Conversation.ID {
        let named = namedConversationID(for: event, from: sender.fingerprint)
        guard case .group(let group) = named else { return named }
        guard let groups else { throw TurnedDown(reason: "this messenger takes part in no group") }
        guard let members = try await groups.members(of: group) else { throw WaitingForGroup() }
        guard members.contains(where: { $0.fingerprint == identity.fingerprint }) else {
            throw TurnedDown(reason: "not a member here")
        }
        guard try await groups.admitsMessage(from: sender.fingerprint, in: group) else { throw WaitingForGroup() }
        return named
    }

    /// The conversation a message from `sender` is filed in: the one it names, once it's admitted there; or, for a
    /// reply that names no subject when the messenger files by subject, the thread of the message it answers, among
    /// the sender's conversations.
    ///
    /// - Throws: As ``admittedConversationID(for:from:)`` does.
    func filedConversationID(
        forMessage event: Event,
        inReplyTo: Message.ID?,
        from sender: PublicIdentity
    ) async throws -> Conversation.ID {
        let named = try await admittedConversationID(for: event, from: sender)
        let scope = lookupScope(filedIn: named)
        guard let inReplyTo, case .person = scope else { return named }
        return try await store.conversationID(holding: inReplyTo, in: scope) ?? named
    }

    /// What the changes held for the message with `id`, now filed in `conversationID`, wait for: the message there,
    /// and, in a thread about a subject, the message in the conversation with its person, where a change that names
    /// no subject waits.
    func heldChangeWaits(for id: Message.ID, in conversationID: Conversation.ID) -> [HeldEvents.Wait] {
        guard case .about(_, let person) = conversationID else { return [.message(conversationID, id)] }
        return [.message(conversationID, id), .message(.direct(person), id)]
    }

    /// Where to look for a message that an event filed in `conversationID` names: there; or, when the messenger files
    /// by subject and the event names none, as an earlier version of this kit sends, in every conversation with its
    /// sender, so it finds a message in a subject's thread.
    func lookupScope(filedIn conversationID: Conversation.ID) -> MessageScope {
        guard filing == .perSubject, case .direct(let person) = conversationID else {
            return .conversation(conversationID)
        }
        return .person(person)
    }

    /// Adds the conversation with `conversationID` to the store when it isn't there yet: the one with `sender`, or
    /// the thread with them about a subject, as a request when `decision` holds them as one, or the group's.
    func addConversation(
        _ conversationID: Conversation.ID,
        with sender: PublicIdentity,
        decision: SenderDecision
    ) async throws {
        switch conversationID {
        case .direct, .about:
            let conversation = Conversation(
                with: sender, about: conversationID.subject, isRequest: decision == .holdAsRequest
            )
            let (_, isNew) = try await store.loadOrAdd(conversation)
            if isNew {
                log.info("""
                    \(redacted: sender.fingerprint) started a conversation, as a request \(conversation.isRequest), \
                    about a subject \(conversation.subject != nil)
                    """)
            }
        case .group(let group):
            try await addGroupConversation(group)
        }
    }

    /// Adds the conversation of `group` to the store when it isn't there yet: the membership holds the group, so its
    /// first message, sent or received, starts it.
    func addGroupConversation(_ group: String) async throws {
        let (_, isNew) = try await store.loadOrAdd(Conversation(group: group))
        if isNew {
            log.info("Started the conversation of group \(redacted: group)")
        }
    }
}

/// An event names a group the membership doesn't hold, or doesn't admit its sender to: it waits for the group.
struct WaitingForGroup: Error {}

/// An event names a group this device has no part in: it's turned down, unanswered.
struct TurnedDown: Error {
    /// Why, for the log.
    let reason: String
}
