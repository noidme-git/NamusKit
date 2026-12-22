import Foundation
import NamusKitIdentity
import NamusKitSync

extension Messenger {
    /// Takes in data sealed to this device's identity: a message, a change to one, or receipts, from whichever
    /// transport carried it.
    ///
    /// The sealing proves who sent it, and the sender policy decides what happens next: nothing from a refused
    /// sender is kept or answered. A message lands in the conversation with its sender, started if it's their first,
    /// as a request when the policy holds them as one, or in the group it names, which the ``GroupMembership`` must
    /// admit them to; nothing for a group is kept or answered when this device isn't a member, or when the messenger
    /// takes part in no group. Its sent date is the sender's, unless their clock ran ahead of this device's, when it's
    /// the time it arrived. Everything but a receipt is answered with a delivery receipt once it's taken in, copies
    /// that arrive twice included, since the sender may still be waiting for one; nothing in a request is answered
    /// until it's accepted.
    ///
    /// Only a message's author can edit or delete it, and of two changes to one message, the later one counts. A
    /// change to a message removed from this device, or kept out of it, is answered and dropped, as the message never
    /// comes. A change that comes before its message is kept, and applied when the message comes; so is anything for
    /// a group the membership doesn't hold, or doesn't admit its sender to, until it does. What's kept waits
    /// unanswered, in memory: should this device forget it, it comes again only if its sender's outbox sends it
    /// again (see ``Arrival/deferred``). A message removed from this device, or older than its retention,
    /// stays out when a copy arrives again, as does one sent more than 30 days before it arrives, which this device
    /// can't tell from a copy of one it removed: that one isn't answered, so a sender whose clock is far behind sees
    /// it fail. Receipts count only from the recipients a message went to; while this device sends no read receipts
    /// and its ``ReceiptPolicy`` is reciprocal, a read receipt counts as delivered.
    ///
    /// - Parameter sealedData: What a transport delivered.
    /// - Returns: What arrived, and what it changed.
    /// - Throws: NamusKitIdentity's `IdentityError` when the data doesn't open; ``MessagingError/unsupportedVersion``
    ///   or ``MessagingError/malformedPayload`` when what it holds can't be read; and
    ///   ``MessagingError/notEditable`` for a change to a message someone else wrote, which is answered all the same
    ///   so the sender stops sending it.
    @discardableResult
    public func receive(_ sealedData: Data) async throws -> Arrival {
        let opened: Event.Opened
        do {
            opened = try Event.open(sealedData, by: identity)
        } catch {
            // Anyone can send data here: what doesn't open or read is turned down.
            log.warning("Turned down \(sealedData.count) bytes that arrived: \(error)")
            throw error
        }
        let event = opened.event
        let sender = opened.sender
        let decision = await senderPolicy(sender)
        guard decision != .refuse else {
            log.info("Refused \(redacted: event.id) from \(redacted: sender.fingerprint), as the sender policy says")
            return .refused
        }
        let arrival = try await log.recordingFailure(to: "take in", event.id) {
            try await handle(event, from: sender, byteCount: opened.byteCount, decision: decision)
        }
        log.debug("""
            Received \(public: event.content.logName) \(redacted: event.id) from \(redacted: sender.fingerprint): \
            \(public: arrival.logName)
            """)
        return arrival
    }

    /// Takes in the events held for `group`, now that its members changed, or holds them again when the group still
    /// doesn't admit their senders; returns how many were held.
    @discardableResult
    func releaseHeldEvents(for group: String) async -> Int {
        let released = heldEvents.take(.group(group))
        guard !released.isEmpty else { return 0 }
        log.debug("Taking in \(released.count) events held for group \(redacted: group)")
        for held in released {
            let decision = await senderPolicy(held.sender)
            guard decision != .refuse else {
                log.info("Refused \(redacted: held.event.id), held for a group, as the sender policy says")
                continue
            }
            do {
                _ = try await handle(held.event, from: held.sender, byteCount: held.byteCount, decision: decision)
            } catch {
                log.warning("Dropped \(redacted: held.event.id), held for a group: \(error)")
            }
        }
        return released.count
    }

    /// Acts on an event that opened and decoded, from a sender the policy doesn't refuse.
    private func handle(
        _ event: Event,
        from sender: PublicIdentity,
        byteCount: Int,
        decision: SenderDecision
    ) async throws -> Arrival {
        if case .receipt(let receipt, let ids) = event.content {
            // Receipts are safe to count twice: the merge drops what changes nothing.
            return try await receiveReceipt(receipt, for: ids, from: sender)
        }
        if receivedEvents.contains(EventKey(sender: sender.fingerprint, id: event.id)) {
            log.debug("\(redacted: event.id) from \(redacted: sender.fingerprint) came before: answered again")
            await acknowledge(event, from: sender, decision: decision)
            return .duplicate
        }
        do {
            switch event.content {
            case .message(let body, let inReplyTo):
                // Answered once it's taken in, or known as a copy; one too old to tell from a copy isn't.
                return try await receiveMessage(
                    event, body: body, inReplyTo: inReplyTo, from: sender, decision: decision
                )
            case .edit, .deletion, .reaction:
                // Answered as it applies: one held for its message waits unanswered until then.
                return try await receiveChange(event, from: sender, byteCount: byteCount, decision: decision)
            case .receipt, .unknown:
                await answer(event, from: sender, decision: decision)
                return .unknown
            }
        } catch is WaitingForGroup {
            // Neither remembered nor answered: it's taken in when the group's members change, or when its sender's
            // outbox sends it again.
            log.debug("""
                Holding \(redacted: event.id) from \(redacted: sender.fingerprint) until group \
                \(redacted: event.group ?? "") admits them
                """)
            hold(event, from: sender, byteCount: byteCount, decision: decision, until: .group(event.group ?? ""))
            return .deferred
        } catch let turnedDown as TurnedDown {
            // Neither remembered nor answered: this device has no part in the group.
            log.info("Turned down a group event from \(redacted: sender.fingerprint): \(public: turnedDown.reason)")
            return .refused
        }
    }

    /// Answers an event taken in: remembers it, so a copy that comes again is known, and acknowledges it.
    private func answer(_ event: Event, from sender: PublicIdentity, decision: SenderDecision) async {
        receivedEvents.insert(EventKey(sender: sender.fingerprint, id: event.id))
        await acknowledge(event, from: sender, decision: decision)
    }

    // MARK: Messages

    /// Takes in a message, and answers it once it's in the store, or known as a copy of one this device received or
    /// removed. One sent before the store's memory of removals begins stays out unanswered: it may be a copy of one
    /// removed and forgotten, or come from a sender whose clock is far behind, who then sees it fail.
    private func receiveMessage(
        _ event: Event,
        body: Message.Body,
        inReplyTo: Message.ID?,
        from sender: PublicIdentity,
        decision: SenderDecision
    ) async throws -> Arrival {
        guard let id = Message.ID(rawValue: event.id) else { throw MessagingError.malformedPayload }
        let sentDate = min(event.date, now())
        let conversationID = try await admittedConversationID(for: event, from: sender)
        // Checked before the conversation is made, so a removed conversation doesn't come back with an old message.
        let exclusion = try await store.exclusion(
            of: id, in: conversationID, by: sender.fingerprint, sentNoLaterThan: sentDate
        )
        switch exclusion {
        case .removed:
            log.debug("Message \(redacted: id) was removed here or is past retention: it stays out")
            await answer(event, from: sender, decision: decision)
            return .duplicate
        case .tooOld:
            log.warning("""
                Turned down \(redacted: id) from \(redacted: sender.fingerprint), unanswered: sent too long ago to \
                tell from a copy of a message removed here
                """)
            return .duplicate
        case nil:
            break
        }
        try await addConversation(conversationID, with: sender, decision: decision)
        let message = Message(
            id: id,
            conversationID: conversationID,
            author: sender.fingerprint,
            direction: .incoming,
            sentDate: sentDate,
            body: body,
            inReplyTo: inReplyTo,
            isRead: false
        )
        guard try await store.add(message) else {
            await answer(event, from: sender, decision: decision)
            return .duplicate
        }
        let held = heldEvents.take(.message(conversationID, id))
        let changed = await applyHeldChanges(held, to: id, in: conversationID)
        if !held.isEmpty {
            log.debug("Applied the \(held.count) changes held for \(redacted: id)")
        }
        await answer(event, from: sender, decision: decision)
        return .message(changed ?? message)
    }

    // MARK: Changes

    /// Takes in an edit, a deletion or a reaction, and answers it once it applies. One for a message that hasn't
    /// come yet is held unanswered, so that should this device forget it, as on a relaunch or past the limits on
    /// what's held, its sender's outbox can send it again, when ``Arrival/deferred`` says; it's answered when the
    /// message comes and it applies. One for a message the store removed or keeps out never applies, as the message
    /// never comes: it's answered, so its sender's outbox stops sending it, and dropped.
    ///
    /// - Throws: ``MessagingError/notEditable`` for an edit or a deletion of a message the sender didn't write,
    ///   answered all the same, since it can never apply.
    private func receiveChange(
        _ event: Event,
        from sender: PublicIdentity,
        byteCount: Int,
        decision: SenderDecision
    ) async throws -> Arrival {
        guard let target = event.target else {
            await answer(event, from: sender, decision: decision)
            return .unknown
        }
        let conversationID = try await admittedConversationID(for: event, from: sender)
        guard try await store.loadMessage(target, in: conversationID, by: nil) != nil else {
            // An edit or a deletion comes from the message's author, after it, so its date bounds the message's; a
            // reaction can come from anyone, and says only which message it names.
            let isAuthors = event.isAuthorsChange
            let exclusion = try await store.exclusion(
                of: target,
                in: conversationID,
                by: isAuthors ? sender.fingerprint : nil,
                sentNoLaterThan: isAuthors ? event.date : nil
            )
            if exclusion != nil {
                log.debug("""
                    The \(public: event.content.logName) of \(redacted: target) from \(redacted: sender.fingerprint) \
                    is for a message kept out here: answered, and dropped
                    """)
                await answer(event, from: sender, decision: decision)
                return .unchanged
            }
            let wait = HeldEvents.Wait.message(conversationID, target)
            log.debug("""
                Holding the \(public: event.content.logName) of \(redacted: target) until it arrives, from \
                \(redacted: sender.fingerprint)
                """)
            hold(event, from: sender, byteCount: byteCount, decision: decision, until: wait)
            // The message may have come while this waited: then whichever takes the held changes applies them.
            guard try await store.loadMessage(target, in: conversationID, by: nil) != nil else { return .deferred }
            let changed = await applyHeldChanges(heldEvents.take(wait), to: target, in: conversationID)
            return changed.map(Arrival.change) ?? .unchanged
        }
        do {
            let arrival = try await applyChange(event, from: sender, in: conversationID)
            await answer(event, from: sender, decision: decision)
            return arrival
        } catch MessagingError.notEditable {
            // It can never apply: answered all the same, so the sender's outbox stops sending it.
            await answer(event, from: sender, decision: decision)
            throw MessagingError.notEditable
        }
    }

    /// Applies an edit, a deletion or a reaction to the message the store holds in `conversationID`.
    ///
    /// - Throws: ``MessagingError/notEditable`` for an edit or a deletion of a message the sender didn't write.
    private func applyChange(
        _ event: Event,
        from sender: PublicIdentity,
        in conversationID: Conversation.ID
    ) async throws -> Arrival {
        let author = sender.fingerprint
        let date = min(event.date, now())
        let changed: Message?
        switch event.content {
        case .edit(let target, let text):
            try await requireMessage(target, in: conversationID, by: author)
            changed = try await store.update(target, in: conversationID, by: author) { message in
                try message.applyEdit(text, by: author, at: date)
            }
        case .deletion(let target):
            try await requireMessage(target, in: conversationID, by: author)
            changed = try await store.update(target, in: conversationID, by: author) { message in
                try message.applyDeletion(by: author)
            }
        case .reaction(let target, let emoji):
            changed = try await store.update(target, in: conversationID) { message in
                !message.isDeleted && message.setReaction(emoji, by: author, at: date)
            }
        case .message, .receipt, .unknown:
            return .unknown
        }
        if let target = event.target {
            log.debug("""
                The \(public: event.content.logName) of \(redacted: target) from \(redacted: author) changed it: \
                \(changed != nil)
                """)
        }
        return changed.map(Arrival.change) ?? .unchanged
    }

    /// Applies the changes that waited for their message, now that the message with `id` is here, oldest first, and
    /// answers each that applied or never can. One that can't apply, such as another sender's edit, is dropped with
    /// a line saying why, and mustn't cost the others theirs; one the store failed to keep stays unanswered, so its
    /// sender's outbox can send it again.
    ///
    /// - Returns: The message as the last change that changed it left it, or nil when none did.
    private func applyHeldChanges(
        _ held: [HeldEvents.Entry],
        to id: Message.ID,
        in conversationID: Conversation.ID
    ) async -> Message? {
        var changed: Message?
        for entry in held {
            do {
                let arrival = try await applyChange(entry.event, from: entry.sender, in: conversationID)
                if case .change(let message) = arrival {
                    changed = message
                }
            } catch {
                log.write("""
                    Dropped the \(public: entry.event.content.logName) held for \(redacted: id) from \
                    \(redacted: entry.sender.fingerprint): \(error)
                    """, at: MessagingError.logLevel(of: error))
                guard case MessagingError.notEditable = error else { continue }
            }
            await answer(entry.event, from: entry.sender, decision: entry.decision)
        }
        return changed
    }

    /// Throws ``MessagingError/notEditable`` unless `author` wrote a message with `id` in `conversationID`.
    ///
    /// Whoever asked for the change logs the refusal; this notes only which check refused it.
    private func requireMessage(
        _ id: Message.ID,
        in conversationID: Conversation.ID,
        by author: Fingerprint
    ) async throws {
        guard try await store.loadMessage(id, in: conversationID, by: author) != nil else {
            log.debug("\(redacted: author) didn't write \(redacted: id), so can't change it")
            throw MessagingError.notEditable
        }
    }

    // MARK: Conversations

    /// The conversation an event from `sender` belongs in: the one with them, or the group it names, which must hold
    /// this device and admit them.
    ///
    /// - Throws: ``WaitingForGroup`` when the membership doesn't hold the group, or doesn't admit the sender to it;
    ///   ``TurnedDown`` when this device isn't a member, or the messenger takes part in no group.
    private func admittedConversationID(
        for event: Event,
        from sender: PublicIdentity
    ) async throws -> Conversation.ID {
        guard let group = event.group else { return .direct(sender.fingerprint) }
        guard let groups else { throw TurnedDown(reason: "this messenger takes part in no group") }
        guard let members = try await groups.members(of: group) else { throw WaitingForGroup() }
        guard members.contains(where: { $0.fingerprint == identity.fingerprint }) else {
            throw TurnedDown(reason: "not a member here")
        }
        guard try await groups.admitsMessage(from: sender.fingerprint, in: group) else { throw WaitingForGroup() }
        return .group(group)
    }

    /// Adds the conversation with `conversationID` to the store when it isn't there yet: the one with `sender`, as a
    /// request when `decision` holds them as one, or the group's.
    private func addConversation(
        _ conversationID: Conversation.ID,
        with sender: PublicIdentity,
        decision: SenderDecision
    ) async throws {
        switch conversationID {
        case .direct:
            let conversation = Conversation(with: sender, isRequest: decision == .holdAsRequest)
            let (_, isNew) = try await store.loadOrAdd(conversation)
            if isNew {
                log.info("""
                    \(redacted: sender.fingerprint) started a conversation, as a request \(conversation.isRequest)
                    """)
            }
        case .group(let group):
            try await addGroupConversation(group)
        }
    }

    /// Keeps `event`, unanswered, until `wait` is met, warning when the oldest events kept are forgotten to make room.
    private func hold(
        _ event: Event,
        from sender: PublicIdentity,
        byteCount: Int,
        decision: SenderDecision,
        until wait: HeldEvents.Wait
    ) {
        let forgotten = heldEvents.hold(event, from: sender, byteCount: byteCount, decision: decision, until: wait)
        if forgotten > 0 {
            log.warning("Forgot the \(forgotten) oldest events held, to keep within the limits on what's held")
        }
    }
}

/// An event names a group the membership doesn't hold, or doesn't admit its sender to: it waits for the group.
private struct WaitingForGroup: Error {}

/// An event names a group this device has no part in: it's turned down, unanswered.
private struct TurnedDown: Error {
    /// Why, for the log.
    let reason: String
}
