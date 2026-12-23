import Foundation
import NamusKitIdentity
import NamusKitSync

extension Messenger {
    // MARK: Sending

    /// Sends a message to everyone in a conversation: its person, or the group's members as the ``GroupMembership``
    /// says now.
    ///
    /// The message is stored at once, queued for each recipient, and moves on as the outbox and the receipts say. A
    /// group's first message starts its conversation in the store, as one that arrives does.
    ///
    /// - Parameters:
    ///   - body: What the message says.
    ///   - conversationID: The conversation.
    ///   - inReplyTo: The message this one replies to, if any.
    /// - Returns: The message as stored.
    /// - Throws: ``MessagingError/emptyMessage`` for a body with nothing to send, or a part without text to stand
    ///   for it, ``MessagingError/tooLarge`` for one too large to send, ``MessagingError/conversationNotFound`` when
    ///   the store holds no such conversation with a person, or the ``GroupMembership`` no such group,
    ///   ``MessagingError/notAMember`` for a group this device isn't in, and ``MessagingError/invalidConversation``
    ///   for a group when the messenger takes part in none.
    @discardableResult
    public func send(
        _ body: Message.Body,
        in conversationID: Conversation.ID,
        inReplyTo: Message.ID? = nil
    ) async throws -> Message {
        let (message, recipientCount) = try await log.recordingFailure(to: "send a message in", conversationID) {
            guard !body.isEmpty else { throw MessagingError.emptyMessage }
            let recipients = try await requireRecipients(in: conversationID)
            let message = Message(
                conversationID: conversationID,
                author: identity.fingerprint,
                direction: .outgoing,
                sentDate: now(),
                body: body,
                inReplyTo: inReplyTo,
                deliveryStates: Dictionary(
                    recipients.map { ($0.fingerprint, DeliveryState.queued) },
                    uniquingKeysWith: { first, _ in first }
                )
            )
            let items = try sealedItems(for: Event(message: message), to: recipients, priority: .high)
            if case .group(let group) = conversationID {
                try await addGroupConversation(group)
            }
            // As filed: a clock set back since the conversation's latest message doesn't file it before that one.
            let stored = try await store.add(message) ?? message
            for item in items {
                await outbox.add(item)
            }
            return (stored, recipients.count)
        }
        log.info("""
            Sent \(redacted: message.id) in \(redacted: conversationID) to \(recipientCount) participants, with \
            \(body.attachments.count) attachments, a reply \(inReplyTo != nil), a part \(body.part != nil)
            """)
        return message
    }

    /// Sends the message with `key` again to the recipients it failed to reach who are still in its conversation.
    ///
    /// - Throws: ``MessagingError/messageNotFound`` when the store holds no such message,
    ///   ``MessagingError/notEditable`` when it isn't one this device sent, or it was deleted, and
    ///   ``MessagingError/notAMember`` when it's in a group this device left.
    public func resend(_ key: Message.Key) async throws {
        let id = key.id
        let failedCount = try await log.recordingFailure(to: "send again", id) {
            let message = try await requireOwnMessage(key)
            let failed = try await requireRecipients(in: message.conversationID).filter { recipient in
                if case .failed = message.deliveryStates[recipient.fingerprint] { return true }
                return false
            }
            guard !failed.isEmpty else { return 0 }
            let items = try sealedItems(for: Event(message: message), to: failed, priority: .high)
            try await store.update(key) { message in
                for recipient in failed {
                    message.deliveryStates[recipient.fingerprint] = .queued
                }
                return true
            }
            for item in items {
                await outbox.add(item)
            }
            return failed.count
        }
        if failedCount > 0 {
            log.info("Sending \(redacted: id) again to the \(failedCount) participants it failed to reach")
        } else {
            log.debug("Message \(redacted: id) failed to reach no one: nothing to send again")
        }
    }

    /// Changes the text of the message with `key`, which this device sent, here and for everyone. Its part, if it
    /// has one, stays: the text should still stand for it.
    ///
    /// - Returns: The message as stored.
    /// - Throws: ``MessagingError/emptyMessage`` for text with nothing to show, ``MessagingError/messageNotFound``
    ///   when the store holds no such message, ``MessagingError/notEditable`` when it isn't one this device sent, it
    ///   was deleted, or it's a step of an offer (see ``Message/Offer``), and ``MessagingError/notAMember`` when it's
    ///   in a group this device left.
    @discardableResult
    public func edit(_ key: Message.Key, text: String) async throws -> Message {
        try await edit(key, text: text, changingPart: { $0 })
    }

    /// Changes the text and the part of the message with `key`, which this device sent, here and for everyone.
    ///
    /// Readers that don't know parts change only the text, so it should say what the new part does.
    ///
    /// - Parameters:
    ///   - key: The message.
    ///   - text: Its new text, which stands for `part`.
    ///   - part: Its new part; nil removes the one it has.
    /// - Returns: The message as stored.
    /// - Throws: ``MessagingError/emptyMessage`` for text with nothing to show, ``MessagingError/messageNotFound``
    ///   when the store holds no such message, ``MessagingError/notEditable`` when it isn't one this device sent, it
    ///   was deleted, or it's a step of an offer or `part` is one (see ``Message/Offer``), and
    ///   ``MessagingError/notAMember`` when it's in a group this device left.
    @discardableResult
    public func edit(_ key: Message.Key, text: String, part: Message.Part?) async throws -> Message {
        try await edit(key, text: text, changingPart: { _ in part })
    }

    /// Edits a message this device sent: its new text, and the part `newPart` gives for the one it has.
    private func edit(
        _ key: Message.Key,
        text: String,
        changingPart newPart: (Message.Part?) -> Message.Part?
    ) async throws -> Message {
        let id = key.id
        let edited = try await log.recordingFailure(to: "edit", id) {
            guard !text.allSatisfy(\.isWhitespace) else { throw MessagingError.emptyMessage }
            let message = try await requireOwnMessage(key)
            let part = newPart(message.body.part)
            // Whether it's a step stays as it was sent, as no edit makes a message one or changes one.
            guard message.admitsEdit(to: part, offerKind: offerKind) else { throw MessagingError.notEditable }
            let recipients = try await requireRecipients(in: message.conversationID)
            let date = now()
            let event = Event(in: message.conversationID, date: date, content: .edit(id, text: text, part: part))
            let items = try sealedItems(for: event, to: recipients, priority: .normal)
            // Checked again as it's written: a deletion may have come while this waited.
            let edited = try await updateOwnMessage(key) { message in
                message.body.text = text
                message.body.part = part
                message.editDate = date
            }
            for item in items {
                await outbox.add(item)
            }
            return edited
        }
        log.info("""
            Edited \(redacted: id), for everyone in \(redacted: edited.conversationID), with a part \
            \(edited.body.part != nil)
            """)
        return edited
    }

    /// Deletes the message with `key`, which this device sent, for everyone: its body and reactions go, and it stays
    /// as a placeholder.
    ///
    /// The deletion goes to everyone in the conversation now, since one the store shows as not yet reached may have
    /// the message already; one who never gets the message drops it. Copies of the message still waiting in the
    /// outbox are never sent.
    ///
    /// - Returns: The message as stored.
    /// - Throws: ``MessagingError/messageNotFound`` when the store holds no such message,
    ///   ``MessagingError/notEditable`` when it isn't one this device sent, or it was deleted already, and
    ///   ``MessagingError/notAMember`` when it's in a group this device left. To remove a message from this device
    ///   alone, use ``removeMessage(_:)``.
    @discardableResult
    public func delete(_ key: Message.Key) async throws -> Message {
        let id = key.id
        let deleted = try await log.recordingFailure(to: "delete for everyone", id) {
            let message = try await requireOwnMessage(key)
            let recipients = try await requireRecipients(in: message.conversationID)
            let event = Event(in: message.conversationID, date: now(), content: .deletion(id))
            let items = try sealedItems(for: event, to: recipients, priority: .normal)
            let deleted = try await updateOwnMessage(key) { message in
                message.markDeleted()
            }
            // By the message's own record of whom it went to: someone taken out since has a copy waiting too.
            await cancelUndelivered(deleted)
            for item in items {
                await outbox.add(item)
            }
            return deleted
        }
        log.info("Deleted \(redacted: id) for everyone in \(redacted: deleted.conversationID)")
        return deleted
    }

    /// Reacts to a message, replacing this device's reaction to it, or takes the reaction back.
    ///
    /// - Parameters:
    ///   - key: The message's key.
    ///   - emoji: The reaction, 1 to 64 bytes of UTF-8, or nil to take it back.
    /// - Returns: The message as stored.
    /// - Throws: ``MessagingError/invalidReaction`` for an empty or overlong reaction,
    ///   ``MessagingError/messageNotFound`` when the store holds no such message, ``MessagingError/notEditable``
    ///   when it was deleted, and ``MessagingError/notAMember`` when it's in a group this device left.
    @discardableResult
    public func react(to key: Message.Key, with emoji: String?) async throws -> Message {
        let id = key.id
        let reacted = try await log.recordingFailure(to: "react to", id) {
            if let emoji, emoji.isEmpty || emoji.utf8.count > Event.maximumEmojiByteCount {
                throw MessagingError.invalidReaction
            }
            guard let message = try await store.loadMessage(key) else { throw MessagingError.messageNotFound }
            guard !message.isDeleted else { throw MessagingError.notEditable }
            let recipients = try await requireRecipients(in: message.conversationID)
            let date = now()
            let event = Event(in: message.conversationID, date: date, content: .reaction(id, emoji: emoji))
            let items = try sealedItems(for: event, to: recipients, priority: .normal)
            let author = identity.fingerprint
            let reacted = try await store.update(key) { message in
                // Checked again as it's written: a deletion may have come while this waited.
                guard !message.isDeleted else { throw MessagingError.notEditable }
                return message.setReaction(emoji, by: author, at: date)
            } ?? message
            for item in items {
                await outbox.add(item)
            }
            return reacted
        }
        log.info("\(public: emoji == nil ? "Took back the reaction to" : "Reacted to") \(redacted: id)")
        return reacted
    }

    /// Marks a message's conversation read up to and including it, and, as the ``ReceiptPolicy`` allows, tells each
    /// author still in the conversation which of their messages were read.
    ///
    /// A request tells nobody: its read receipts go when the person accepts it, with ``acceptRequest(_:)``. Nor does
    /// a group this device left.
    ///
    /// - Parameter message: The key of the last message read, such as the latest one on screen.
    /// - Returns: The messages this marked read, oldest first.
    /// - Throws: ``MessagingError/messageNotFound`` when the store holds no such message.
    @discardableResult
    public func markRead(through message: Message.Key) async throws -> [Message] {
        let conversationID = message.conversationID
        let read = try await store.markRead(through: message)
        log.info("Marked \(read.count) messages of \(redacted: conversationID) read")
        guard !read.isEmpty else { return read }
        guard receiptPolicy.sendsReadReceipts else {
            log.debug("Read receipts are off: none sent")
            return read
        }
        guard let conversation = try await store.loadConversation(conversationID) else { return read }
        guard !conversation.isRequest else {
            log.debug("\(redacted: conversationID) is a request: no read receipt until it's accepted")
            return read
        }
        let recipients: [Fingerprint: PublicIdentity]
        do {
            recipients = Dictionary(
                try await requireRecipients(in: conversationID).map { ($0.fingerprint, $0) },
                uniquingKeysWith: { first, _ in first }
            )
        } catch {
            // Marked read all the same: only the receipts can't go.
            log.write(
                "No read receipts for \(redacted: conversationID): \(error)",
                at: MessagingError.logLevel(of: error)
            )
            return read
        }
        var idsByAuthor: [Fingerprint: [String]] = [:]
        for message in read where !message.isDeleted {
            idsByAuthor[message.author, default: []].append(message.id.rawValue)
        }
        for (author, ids) in idsByAuthor {
            guard let person = recipients[author] else {
                log.debug("\(redacted: author) isn't in \(redacted: conversationID) any more: no read receipt")
                continue
            }
            await sendReceipt(.read, for: ids, to: person)
        }
        return read
    }

    // MARK: Helpers

    /// Sends a receipt for the events with `ids` to `person`, in as many receipts as it takes.
    func sendReceipt(_ receipt: Outbox.Receipt, for ids: [String], to person: PublicIdentity) async {
        var remaining = ids[...]
        while !remaining.isEmpty {
            let chunk = Array(remaining.prefix(Event.maximumAcknowledgedCount))
            remaining = remaining.dropFirst(chunk.count)
            let date = now()
            let event = Event(id: Message.ID().rawValue, group: nil, date: date, content: .receipt(receipt, ids: chunk))
            do {
                guard let item = try sealedItems(
                    for: event,
                    to: [person],
                    priority: receipt == .read ? .low : .normal,
                    expirationDate: date.addingTimeInterval(Self.receiptLifetime)
                ).first else { continue }
                receiptItems.insert(ItemKey(id: item.id, destination: item.destination))
                await outbox.add(item)
                log.debug("""
                    Sent a \(public: receipt.logName) receipt for \(chunk.count) messages to \
                    \(redacted: person.fingerprint)
                    """)
            } catch {
                log.error("Couldn't send a \(public: receipt.logName) receipt: \(error)")
            }
        }
    }

    /// The outbox items that carry `event`, sealed to each of `recipients`.
    func sealedItems(
        for event: Event,
        to recipients: [PublicIdentity],
        priority: Outbox.Priority,
        expirationDate: Date? = nil
    ) throws -> [Outbox.Item] {
        try recipients.map { recipient in
            Outbox.Item(
                id: event.id,
                destination: recipient.destination,
                payload: try event.sealed(from: identity, to: recipient),
                priority: priority,
                expirationDate: expirationDate
            )
        }
    }

    func requireConversation(_ id: Conversation.ID) async throws -> Conversation {
        guard let conversation = try await store.loadConversation(id) else { throw MessagingError.conversationNotFound }
        return conversation
    }

    /// Everyone what's sent in the conversation with `id` is sealed to now: its person, or the group's members but
    /// this device, as the ``GroupMembership`` says.
    ///
    /// - Throws: ``MessagingError/conversationNotFound`` when the store holds no such conversation with a person, or
    ///   the membership no such group; ``MessagingError/notAMember`` when this device isn't among the group's members;
    ///   and ``MessagingError/invalidConversation`` for a group, when the messenger takes part in none.
    func requireRecipients(in id: Conversation.ID) async throws -> [PublicIdentity] {
        switch id {
        case .direct, .about:
            // A stored conversation with a person always holds them.
            return try await requireConversation(id).person.map { [$0] } ?? []
        case .group(let group):
            guard let groups else { throw MessagingError.invalidConversation }
            guard let members = try await groups.members(of: group) else { throw MessagingError.conversationNotFound }
            guard members.contains(where: { $0.fingerprint == identity.fingerprint }) else {
                throw MessagingError.notAMember
            }
            var seen: Set<Fingerprint> = [identity.fingerprint]
            return members.filter { seen.insert($0.fingerprint).inserted }
        }
    }

    /// The message with `key`, which this device sent and didn't delete.
    func requireOwnMessage(_ key: Message.Key) async throws -> Message {
        guard let message = try await store.loadMessage(key) else { throw MessagingError.messageNotFound }
        guard message.isOwnAndNotDeleted(by: identity.fingerprint) else { throw MessagingError.notEditable }
        return message
    }

    /// Changes the message with `key` this device sent with `change`, checking as it's written that it's still one
    /// this device sent and didn't delete.
    ///
    /// - Returns: The message as saved.
    private func updateOwnMessage(
        _ key: Message.Key,
        _ change: @escaping @Sendable (inout Message) -> Void
    ) async throws -> Message {
        let author = identity.fingerprint
        let updated = try await store.update(key) { message in
            guard message.isOwnAndNotDeleted(by: author) else { throw MessagingError.notEditable }
            change(&message)
            return true
        }
        guard let updated else { throw MessagingError.messageNotFound }
        return updated
    }
}

extension Message {
    /// Whether the message is one `identity` sent from this device and didn't delete.
    func isOwnAndNotDeleted(by identity: Fingerprint) -> Bool {
        direction == .outgoing && author == identity && !isDeleted
    }
}
