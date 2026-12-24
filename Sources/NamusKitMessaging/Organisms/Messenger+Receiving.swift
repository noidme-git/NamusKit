import Foundation
import NamusKitIdentity
import NamusKitSync

extension Messenger {
    /// Takes in data sealed to this device's identity: a message, a change to one, or receipts, from whichever
    /// transport carried it.
    ///
    /// The sealing proves who sent it, and the sender policy decides what happens next: nothing from a refused sender
    /// is kept or answered. A message lands in the conversation with its sender, started if it's their first, as a
    /// request when the policy holds them as one and no conversation with them is accepted; in the thread with them
    /// about the subject it names, when the messenger files by subject (see ``ConversationFiling``); or in the group it
    /// names, which the ``GroupMembership`` must admit them to. Nothing for a group is kept or answered when this
    /// device isn't a member, or when the messenger takes part in no group. Its sent date is the sender's, unless
    /// their clock ran ahead of this device's, when it's the time it arrived; the store files it after the messages
    /// before it all the same (see ``Message/historyDate``). Everything but a receipt is answered with a delivery
    /// receipt once it's taken in, copies that arrive twice included, since the sender may still be waiting for one;
    /// nothing in a request is answered until it's accepted.
    ///
    /// Only a message's author can edit or delete it, no one edits a step of an offer (see ``Message/Offer``), and of
    /// two changes to one message, the later one counts. A
    /// change to a message removed from this device, or kept out of it, is answered and dropped, as the message never
    /// comes. A change that comes before its message is kept, and applied when the message comes; so is anything for
    /// a group the membership doesn't hold, or doesn't admit its sender to, until it does. What's kept waits
    /// unanswered, in memory: should this device forget it, it comes again only if its sender's outbox sends it
    /// again (see ``Arrival/deferred``). A message removed from this device, by its person or by retention, stays out
    /// when a copy arrives again. Retention goes by arrival, so a message that comes late is taken in. Two stay out
    /// unanswered, so their senders see them fail: one sent more than 30 days before it arrives, which this device
    /// can't tell from a copy of one it removed, and one that arrives before a retention cutoff an app set later than
    /// now. Receipts count only from the recipients a message went to; while this device sends no read receipts and
    /// its ``ReceiptPolicy`` is reciprocal, a read receipt counts as delivered.
    ///
    /// - Parameter sealedData: What a transport delivered.
    /// - Returns: What arrived, and what it changed.
    /// - Throws: NamusKitIdentity's `IdentityError` when the data doesn't open; ``MessagingError/unsupportedVersion``
    ///   or ``MessagingError/malformedPayload`` when what it holds can't be read; and
    ///   ``MessagingError/notEditable`` for a change to a message someone else wrote, or an edit of a step of an
    ///   offer or into one, which is answered all the same so the sender stops sending it.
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
            await sendReceipt(.delivered, for: [event.id], to: sender)
            return .duplicate
        }
        do {
            switch event.content {
            case .message(let body, let inReplyTo):
                // Answered once it's taken in, or known as a copy; one too old to tell from a copy isn't.
                return try await receiveMessage(
                    event, body: body, inReplyTo: inReplyTo, from: sender, decision: decision
                )
            case .edit(let target, _, _), .deletion(let target), .reaction(let target, _):
                // Answered as it applies: one held for its message waits unanswered until then.
                return try await receiveChange(
                    event, of: target, from: sender, byteCount: byteCount, decision: decision
                )
            case .receipt, .unknown:
                // Filed as anything else is, so nothing for a group is answered unless the group admits its sender.
                let filedIn = try await admittedConversationID(for: event, from: sender)
                await answer(event, from: sender, decision: decision, in: filedIn)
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

    /// Answers an event taken in, filed in `conversationID`, and remembers it, so a copy that comes again is answered
    /// at once. One in a request isn't answered yet, nor remembered: a copy is taken in as it was, and stays
    /// unanswered while the request does.
    private func answer(
        _ event: Event,
        from sender: PublicIdentity,
        decision: SenderDecision,
        in conversationID: Conversation.ID
    ) async {
        guard await acknowledge(event, from: sender, decision: decision, in: conversationID) else { return }
        receivedEvents.insert(EventKey(sender: sender.fingerprint, id: event.id))
    }

    // MARK: Messages

    /// Takes in a message, and answers it once it's in the store, or known as a copy of one this device received or
    /// removed. One sent before the store's memory of removals begins stays out unanswered: it may be a copy of one
    /// removed and forgotten, or come from a sender whose clock is far behind, who then sees it fail. So does one that
    /// arrives before a retention cutoff, which retention would remove at once.
    private func receiveMessage(
        _ event: Event,
        body: Message.Body,
        inReplyTo: Message.ID?,
        from sender: PublicIdentity,
        decision: SenderDecision
    ) async throws -> Arrival {
        guard let id = Message.ID(rawValue: event.id) else { throw MessagingError.malformedPayload }
        let sentDate = min(event.date, now())
        let conversationID = try await filedConversationID(forMessage: event, inReplyTo: inReplyTo, from: sender)
        // Checked before the conversation is made, so a removed conversation doesn't come back with an old message.
        let exclusion = try await store.exclusion(
            of: id, in: .conversation(conversationID), by: sender.fingerprint, sentNoLaterThan: sentDate
        )
        switch exclusion {
        case .removed:
            log.debug("Message \(redacted: id) was removed here or is past retention: it stays out")
            await answer(event, from: sender, decision: decision, in: conversationID)
            return .duplicate
        case .tooOld:
            log.warning("""
                Turned down \(redacted: id) from \(redacted: sender.fingerprint), unanswered: sent too long ago to \
                tell from a copy of a message removed here
                """)
            return .duplicate
        case .pastRetention:
            log.info("Turned down \(redacted: id): arrived before its conversation's retention cutoff")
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
        guard let filed = try await store.add(message) else {
            await answer(event, from: sender, decision: decision, in: conversationID)
            return .duplicate
        }
        let held = heldEvents.take(heldChangeWaits(for: id, in: conversationID))
        let changed = await applyHeldChanges(held, to: id, in: conversationID)
        if !held.isEmpty {
            log.debug("Applied the \(held.count) changes held for \(redacted: id)")
        }
        await answer(event, from: sender, decision: decision, in: conversationID)
        return .message(changed ?? filed)
    }

    // MARK: Changes

    /// Takes in an edit, a deletion or a reaction of the message with `target`, and answers it once it applies. One
    /// for a message that hasn't come yet is held unanswered, so that should this device forget it, as on a relaunch
    /// or past the limits on what's held, its sender's outbox can send it again, when ``Arrival/deferred`` says; it's
    /// answered when the message comes and it applies. One for a message the store removed or keeps out never
    /// applies, as the message never comes: it's answered, so its sender's outbox stops sending it, and dropped.
    ///
    /// - Throws: ``MessagingError/notEditable`` for an edit or a deletion of a message the sender didn't write, or an
    ///   edit of a step of an offer or into one, answered all the same, since it can never apply.
    private func receiveChange(
        _ event: Event,
        of target: Message.ID,
        from sender: PublicIdentity,
        byteCount: Int,
        decision: SenderDecision
    ) async throws -> Arrival {
        let filedIn = try await admittedConversationID(for: event, from: sender)
        // One that names no subject finds its message in a subject's thread too.
        let scope = lookupScope(filedIn: filedIn)
        guard let conversationID = try await store.conversationID(holding: target, in: scope) else {
            // An edit or a deletion comes from the message's author, after it, so its date bounds the message's; a
            // reaction can come from anyone, and says only which message it names.
            let isAuthors = event.isAuthorsChange
            let exclusion = try await store.exclusion(
                of: target,
                in: scope,
                by: isAuthors ? sender.fingerprint : nil,
                sentNoLaterThan: isAuthors ? event.date : nil
            )
            // A retention cutoff keeps out what arrives now, not the message, which may arrive once it has passed.
            if let exclusion, exclusion != .pastRetention {
                log.debug("""
                    The \(public: event.content.logName) of \(redacted: target) from \(redacted: sender.fingerprint) \
                    is for a message kept out here: answered, and dropped
                    """)
                await answer(event, from: sender, decision: decision, in: filedIn)
                return .unchanged
            }
            let wait = HeldEvents.Wait.message(filedIn, target)
            log.debug("""
                Holding the \(public: event.content.logName) of \(redacted: target) until it arrives, from \
                \(redacted: sender.fingerprint)
                """)
            hold(event, from: sender, byteCount: byteCount, decision: decision, until: wait)
            // The message may have come while this waited: then whichever takes the held changes applies them.
            guard let arrived = try await store.conversationID(holding: target, in: scope) else { return .deferred }
            let changed = await applyHeldChanges(heldEvents.take(wait), to: target, in: arrived)
            return changed.map(Arrival.change) ?? .unchanged
        }
        do {
            let arrival = try await applyChange(event, from: sender, in: conversationID)
            await answer(event, from: sender, decision: decision, in: conversationID)
            return arrival
        } catch MessagingError.notEditable {
            // It can never apply: answered all the same, so the sender's outbox stops sending it.
            await answer(event, from: sender, decision: decision, in: conversationID)
            throw MessagingError.notEditable
        }
    }

    /// Applies an edit, a deletion or a reaction to the message the store holds in `conversationID`.
    ///
    /// - Throws: ``MessagingError/notEditable`` for an edit or a deletion of a message the sender didn't write, or an
    ///   edit of a step of an offer or into one.
    private func applyChange(
        _ event: Event,
        from sender: PublicIdentity,
        in conversationID: Conversation.ID
    ) async throws -> Arrival {
        let author = sender.fingerprint
        let date = min(event.date, now())
        let changed: Message?
        switch event.content {
        case .edit(let target, let text, let part):
            let key = Message.Key(conversationID: conversationID, author: author, id: target)
            try await requireMessage(key)
            let offerKind = offerKind
            changed = try await store.update(key) { message in
                guard message.admitsEdit(to: part, offerKind: offerKind) else { throw MessagingError.notEditable }
                return try message.applyEdit(text, part: part, by: author, at: date)
            }
        case .deletion(let target):
            let key = Message.Key(conversationID: conversationID, author: author, id: target)
            try await requireMessage(key)
            changed = try await store.update(key) { message in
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
            await answer(entry.event, from: entry.sender, decision: entry.decision, in: conversationID)
        }
        return changed
    }

    /// Throws ``MessagingError/notEditable`` unless the store holds the message with `key`: its author wrote it there.
    ///
    /// Whoever asked for the change logs the refusal; this notes only which check refused it.
    private func requireMessage(_ key: Message.Key) async throws {
        guard try await store.loadMessage(key.id, in: key.conversationID, by: key.author) != nil else {
            log.debug("\(redacted: key.author) didn't write \(redacted: key.id), so can't change it")
            throw MessagingError.notEditable
        }
    }

    // MARK: Held events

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
