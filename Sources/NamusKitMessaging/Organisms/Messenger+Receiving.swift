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
    /// Everything but a receipt is answered with a delivery receipt, copies that arrive twice included, since the
    /// sender may still be waiting for one; nothing in a request is answered until it's accepted.
    ///
    /// Only a message's author can edit or delete it, and of two changes to one message, the later one counts. A
    /// change that comes before its message is kept, and applied when the message comes; so is anything for a group
    /// the store doesn't hold, or doesn't list its sender in, until the group's conversation is saved. A message
    /// removed from this device, or older than its retention, stays out when a copy arrives again. Receipts count
    /// only from the participants a message went to; while this device sends no read receipts and its
    /// ``ReceiptPolicy`` is reciprocal, a read receipt counts as delivered.
    ///
    /// - Parameter sealedData: What a transport delivered.
    /// - Returns: What arrived, and what it changed.
    /// - Throws: NamusKitIdentity's `IdentityError` when the data doesn't open; ``MessagingError/unsupportedVersion``
    ///   or ``MessagingError/malformedPayload`` when what it holds can't be read; and
    ///   ``MessagingError/notEditable`` for a change to a message someone else wrote, which is answered all the same
    ///   so the sender stops sending it.
    @discardableResult
    public func receive(_ sealedData: Data) async throws -> Arrival {
        let bytes: Data
        let sender: PublicIdentity
        let event: Event
        do {
            (bytes, sender) = try identity.open(sealedData)
            event = try Event(decoding: bytes)
        } catch {
            // Anyone can send data here: what doesn't open or read is turned down.
            log.warning("Turned down \(sealedData.count) bytes that arrived: \(error)")
            throw error
        }
        let decision = await senderPolicy(sender)
        guard decision != .refuse else {
            log.info("Refused \(redacted: event.id) from \(redacted: sender.fingerprint), as the sender policy says")
            return .refused
        }
        let arrival = try await log.recordingFailure(to: "take in", event.id) {
            try await handle(event, from: sender, byteCount: bytes.count, decision: decision)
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
        let key = EventKey(sender: sender.fingerprint, id: event.id)
        if receivedEvents.contains(key) {
            log.debug("\(redacted: event.id) from \(redacted: sender.fingerprint) came before: answered again")
            await acknowledge(event, from: sender, decision: decision)
            return .duplicate
        }
        let arrival: Arrival
        do {
            switch event.content {
            case .message(let body, let inReplyTo):
                arrival = try await receiveMessage(
                    event, body: body, inReplyTo: inReplyTo, from: sender, decision: decision
                )
            case .edit, .deletion, .reaction:
                arrival = try await receiveChange(event, from: sender, byteCount: byteCount, decision: decision)
            case .receipt, .unknown:
                arrival = .unknown
            }
        } catch is WaitingForGroup {
            // Neither remembered nor answered: it's taken in when the group's conversation is saved, or sent again.
            log.debug("""
                Holding \(redacted: event.id) from \(redacted: sender.fingerprint) until group \
                \(redacted: event.group ?? "") lists them
                """)
            hold(event, from: sender, byteCount: byteCount, until: .group(event.group ?? ""))
            return .deferred
        } catch MessagingError.notEditable {
            // It can never apply: answered all the same, so the sender's outbox stops sending it.
            receivedEvents.insert(key)
            await acknowledge(event, from: sender, decision: decision)
            throw MessagingError.notEditable
        }
        receivedEvents.insert(key)
        await acknowledge(event, from: sender, decision: decision)
        return arrival
    }

    // MARK: Messages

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
        if try await store.wasRemoved(id, in: conversationID, by: sender.fingerprint, sentDate: sentDate) {
            log.debug("Message \(redacted: id) was removed here, or is past retention: it stays out")
            return .duplicate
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
        guard try await store.add(message) else { return .duplicate }
        var latest = message
        let held = heldEvents.take(.message(conversation.id, id))
        for change in held {
            if case .change(let changed)? = await applyHeldChange(change, to: id, in: conversation.id) {
                latest = changed
            }
        }
        if !held.isEmpty {
            log.debug("Applied the \(held.count) changes held for \(redacted: id)")
        }
        return .message(latest)
    }

    // MARK: Changes

    private func receiveChange(
        _ event: Event,
        from sender: PublicIdentity,
        byteCount: Int,
        decision: SenderDecision
    ) async throws -> Arrival {
        guard let target = event.target else { return .unknown }
        let conversationID = try await conversation(for: event, from: sender, decision: decision, creating: false).id
        guard try await store.loadMessage(target, in: conversationID, by: nil) != nil else {
            let wait = HeldEvents.Wait.message(conversationID, target)
            log.debug("""
                Holding the \(public: event.content.logName) of \(redacted: target) until it arrives, from \
                \(redacted: sender.fingerprint)
                """)
            hold(event, from: sender, byteCount: byteCount, until: wait)
            // The message may have come while this waited: then whichever takes the held changes applies them.
            guard try await store.loadMessage(target, in: conversationID, by: nil) != nil else { return .deferred }
            var arrival = Arrival.deferred
            for held in heldEvents.take(wait) {
                if let applied = await applyHeldChange(held, to: target, in: conversationID) {
                    arrival = applied
                }
            }
            return arrival
        }
        return try await applyChange(event, from: sender, in: conversationID)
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

    /// Applies a change that waited for its message, now that the message with `id` is here, or drops it with a
    /// line saying why: one that can't apply, such as another sender's edit, mustn't cost the others theirs.
    ///
    /// - Returns: What the change did, or nil when it was dropped.
    private func applyHeldChange(
        _ held: HeldEvents.Entry,
        to id: Message.ID,
        in conversationID: Conversation.ID
    ) async -> Arrival? {
        do {
            return try await applyChange(held.event, from: held.sender, in: conversationID)
        } catch {
            log.write("""
                Dropped the \(public: held.event.content.logName) held for \(redacted: id) from \
                \(redacted: held.sender.fingerprint): \(error)
                """, at: MessagingError.logLevel(of: error))
            return nil
        }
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

    /// Keeps `event` until `wait` is met, warning when the oldest events kept are forgotten to make room.
    private func hold(_ event: Event, from sender: PublicIdentity, byteCount: Int, until wait: HeldEvents.Wait) {
        let forgotten = heldEvents.hold(event, from: sender, byteCount: byteCount, until: wait)
        if forgotten > 0 {
            log.warning("Forgot the \(forgotten) oldest events held, to keep within the limits on what's held")
        }
    }
}

/// An event names a group the store doesn't hold, or doesn't list its sender in: it waits for the group.
private struct WaitingForGroup: Error {}
