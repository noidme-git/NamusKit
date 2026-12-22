import Foundation
import NamusKitIdentity
import NamusKitSync

extension Messenger {
    /// Takes in data sealed to this device's identity: a message, a change to one, or receipts, from whichever
    /// transport carried it.
    ///
    /// The sealing proves who sent it, and the sender policy decides what happens next: nothing from a refused
    /// sender is kept or answered. A message lands in the conversation with its sender, started if it's their first,
    /// as a request when the policy holds them as one, or in the group it names, whose participant they must be. Its
    /// sent date is the sender's, unless their clock ran ahead of this device's, when it's the time it arrived.
    /// Everything but a receipt is answered with a delivery receipt once it's taken in, copies that arrive twice
    /// included, since the sender may still be waiting for one; nothing in a request is answered until it's accepted.
    ///
    /// Only a message's author can edit or delete it, and of two changes to one message, the later one counts. A
    /// change that comes before its message is kept, and applied when the message comes; so is anything for a group
    /// the store doesn't hold, or doesn't list its sender in, until the group's conversation is saved. What's kept
    /// waits unanswered, in memory, so its sender's outbox sends it again should this device forget it. A message
    /// removed from this device, or older than its retention, stays out when a copy arrives again, as does one sent
    /// more than 30 days before it arrives, which this device can't tell from a copy of one it removed: that one
    /// isn't answered, so a sender whose clock is far behind sees it fail. Receipts count only from the participants
    /// a message went to; while this device sends no read receipts and its ``ReceiptPolicy`` is reciprocal, a read
    /// receipt counts as delivered.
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

    /// Takes in the events held for `group`, now that its conversation was saved.
    func releaseHeldEvents(for group: String) async {
        let released = heldEvents.take(.group(group))
        guard !released.isEmpty else { return }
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
            // Neither remembered nor answered: it's taken in when the group's conversation is saved, or sent again.
            log.debug("""
                Holding \(redacted: event.id) from \(redacted: sender.fingerprint) until group \
                \(redacted: event.group ?? "") lists them
                """)
            hold(event, from: sender, byteCount: byteCount, decision: decision, until: .group(event.group ?? ""))
            return .deferred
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
        let conversationID = event.group.map(Conversation.ID.group) ?? .direct(sender.fingerprint)
        // Checked before the conversation is made, so a removed conversation doesn't come back with an old message.
        switch try await store.exclusion(of: id, in: conversationID, by: sender.fingerprint, sentDate: sentDate) {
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
        let conversation = try await conversation(for: event, from: sender, decision: decision, creating: true)
        let message = Message(
            id: id,
            conversationID: conversation.id,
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
        let held = heldEvents.take(.message(conversation.id, id))
        let changed = await applyHeldChanges(held, to: id, in: conversation.id)
        if !held.isEmpty {
            log.debug("Applied the \(held.count) changes held for \(redacted: id)")
        }
        await answer(event, from: sender, decision: decision)
        return .message(changed ?? message)
    }

    // MARK: Changes

    /// Takes in an edit, a deletion or a reaction, and answers it once it applies. One for a message that hasn't
    /// come yet is held unanswered, so its sender's outbox sends it again should this device forget it, as on a
    /// relaunch or past the limits on what's held; it's answered when the message comes and it applies.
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
        let conversationID = try await conversation(for: event, from: sender, decision: decision, creating: false).id
        guard try await store.loadMessage(target, in: conversationID, by: nil) != nil else {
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
    /// sender sends it again.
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

    // MARK: Receipts

    private func receiveReceipt(
        _ receipt: Outbox.Receipt,
        for ids: [String],
        from sender: PublicIdentity
    ) async throws -> Arrival {
        let counted: Outbox.Receipt = receipt == .read && !receiptPolicy.countsReadReceipts ? .delivered : receipt
        if counted != receipt {
            log.debug("A read receipt counts as delivered: this device sends none, and reads are reciprocal")
        }
        let state: DeliveryState = counted == .read ? .read : .delivered
        // The store first, in one go, so the receipt's own result says what it changed, rather than the outbox's
        // updates; and only this device's own messages, whatever else uses the IDs.
        let changed = try await store.mergeDeliveryState(
            state,
            for: sender.fingerprint,
            of: ids.compactMap(Message.ID.init(rawValue:)),
            by: identity.fingerprint
        )
        for id in ids {
            await outbox.acknowledge(id, from: sender.destination, as: counted)
        }
        log.debug("""
            A \(public: counted.logName) receipt from \(redacted: sender.fingerprint) for \(ids.count) messages moved \
            \(changed.count) on
            """)
        return .receipts(changed)
    }

    /// Answers an event with a delivery receipt, unless it's a receipt itself or it's in a request.
    private func acknowledge(_ event: Event, from sender: PublicIdentity, decision: SenderDecision) async {
        guard event.isAcknowledged else { return }
        if event.group == nil {
            let conversation = try? await store.loadConversation(.direct(sender.fingerprint))
            let isRequest = conversation.map(\.isRequest) ?? (decision != .accept)
            guard !isRequest else {
                log.debug("Not answering \(redacted: event.id): the conversation is a request")
                return
            }
        }
        await sendReceipt(.delivered, for: [event.id], to: sender)
    }

    // MARK: Conversations

    /// The conversation an event from `sender` belongs in: the one with them, or the group it names, whose
    /// participant they must be.
    ///
    /// - Parameter creating: Whether to add the conversation with the sender to the store when it isn't there, as a
    ///   request when `decision` holds them as one. When it isn't added, it's returned unsaved.
    /// - Throws: ``WaitingForGroup`` when the store doesn't hold the group, or doesn't list the sender in it.
    private func conversation(
        for event: Event,
        from sender: PublicIdentity,
        decision: SenderDecision,
        creating: Bool
    ) async throws -> Conversation {
        guard let group = event.group else {
            let conversation = Conversation(with: sender, isRequest: decision == .holdAsRequest)
            guard creating else { return conversation }
            let (stored, isNew) = try await store.loadOrAdd(conversation)
            if isNew {
                log.info("""
                    \(redacted: sender.fingerprint) started a conversation, as a request \(conversation.isRequest)
                    """)
            }
            return stored
        }
        guard let conversation = try await store.loadConversation(.group(group)),
              conversation.participant(sender.fingerprint) != nil
        else { throw WaitingForGroup() }
        return conversation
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

/// An event names a group the store doesn't hold, or doesn't list its sender in: it waits for the group.
private struct WaitingForGroup: Error {}
