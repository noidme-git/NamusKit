import Foundation
import NamusKitIdentity
import NamusKitSync

extension Messenger {
    // MARK: Sending

    /// Sends a message to everyone in a conversation.
    ///
    /// The message is stored at once, queued for each participant, and moves on as the outbox and the receipts say.
    ///
    /// - Parameters:
    ///   - body: What the message says.
    ///   - conversationID: The conversation.
    ///   - inReplyTo: The message this one replies to, if any.
    /// - Returns: The message as stored.
    /// - Throws: ``MessagingError/emptyMessage`` for a body with nothing to show, ``MessagingError/tooLarge`` for
    ///   one too large to send, and ``MessagingError/conversationNotFound`` when the store holds no such conversation.
    @discardableResult
    public func send(
        _ body: Message.Body,
        in conversationID: Conversation.ID,
        inReplyTo: Message.ID? = nil
    ) async throws -> Message {
        let (message, participantCount) = try await log.recordingFailure(to: "send a message in", conversationID) {
            guard !body.isEmpty else { throw MessagingError.emptyMessage }
            let conversation = try await requireConversation(conversationID)
            let message = Message(
                conversationID: conversationID,
                author: identity.fingerprint,
                direction: .outgoing,
                sentDate: now(),
                body: body,
                inReplyTo: inReplyTo,
                deliveryStates: Dictionary(
                    conversation.participants.map { ($0.fingerprint, DeliveryState.queued) },
                    uniquingKeysWith: { first, _ in first }
                )
            )
            let event = Event(message: message, in: conversation)
            let items = try sealedItems(for: event, to: conversation.participants, priority: .high)
            try await store.add(message)
            for item in items {
                await outbox.add(item)
            }
            return (message, conversation.participants.count)
        }
        log.info("""
            Sent \(redacted: message.id) in \(redacted: conversationID) to \(participantCount) participants, with \
            \(body.attachments.count) attachments, a reply \(inReplyTo != nil)
            """)
        return message
    }

    /// Sends a message again to the participants it failed to reach.
    ///
    /// - Throws: ``MessagingError/messageNotFound`` when the store holds no such message, and
    ///   ``MessagingError/notEditable`` when it isn't one this device sent, or it was deleted.
    public func resend(_ id: Message.ID) async throws {
        let failedCount = try await log.recordingFailure(to: "send again", id) {
            let message = try await requireOwnMessage(id)
            let conversation = try await requireConversation(message.conversationID)
            let failed = conversation.participants.filter { participant in
                if case .failed = message.deliveryStates[participant.fingerprint] { return true }
                return false
            }
            guard !failed.isEmpty else { return 0 }
            let items = try sealedItems(for: Event(message: message, in: conversation), to: failed, priority: .high)
            try await store.update(id, by: identity.fingerprint) { message in
                for participant in failed {
                    message.deliveryStates[participant.fingerprint] = .queued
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

    /// Changes the text of a message this device sent, here and for everyone.
    ///
    /// - Returns: The message as stored.
    /// - Throws: ``MessagingError/emptyMessage`` for text with nothing to show, ``MessagingError/messageNotFound``
    ///   when the store holds no such message, and ``MessagingError/notEditable`` when it isn't one this device sent,
    ///   or it was deleted.
    @discardableResult
    public func edit(_ id: Message.ID, text: String) async throws -> Message {
        let edited = try await log.recordingFailure(to: "edit", id) {
            guard !text.allSatisfy(\.isWhitespace) else { throw MessagingError.emptyMessage }
            let message = try await requireOwnMessage(id)
            let conversation = try await requireConversation(message.conversationID)
            let date = now()
            let event = Event(conversation: conversation, date: date, content: .edit(id, text: text))
            let items = try sealedItems(for: event, to: conversation.participants, priority: .normal)
            // Checked again as it's written: a deletion may have come while this waited.
            let edited = try await updateOwnMessage(id) { message in
                message.body.text = text
                message.editDate = date
            }
            for item in items {
                await outbox.add(item)
            }
            return edited
        }
        log.info("Edited \(redacted: id), for everyone in \(redacted: edited.conversationID)")
        return edited
    }

    /// Deletes a message this device sent, for everyone: its body and reactions go, and it stays as a placeholder.
    ///
    /// The deletion goes to every participant, since one the store shows as not yet reached may have the message
    /// already; one who never gets the message drops it. Copies of the message still waiting in the outbox are never
    /// sent.
    ///
    /// - Returns: The message as stored.
    /// - Throws: ``MessagingError/messageNotFound`` when the store holds no such message, and
    ///   ``MessagingError/notEditable`` when it isn't one this device sent, or it was deleted already. To remove a
    ///   message from this device alone, use ``removeMessage(_:)``.
    @discardableResult
    public func delete(_ id: Message.ID) async throws -> Message {
        let deleted = try await log.recordingFailure(to: "delete for everyone", id) {
            let message = try await requireOwnMessage(id)
            let conversation = try await requireConversation(message.conversationID)
            let event = Event(conversation: conversation, date: now(), content: .deletion(id))
            let items = try sealedItems(for: event, to: conversation.participants, priority: .normal)
            let deleted = try await updateOwnMessage(id) { message in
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
    ///   - id: The message.
    ///   - emoji: The reaction, 1 to 64 bytes of UTF-8, or nil to take it back.
    /// - Returns: The message as stored.
    /// - Throws: ``MessagingError/invalidReaction`` for an empty or overlong reaction,
    ///   ``MessagingError/messageNotFound`` when the store holds no such message, and ``MessagingError/notEditable``
    ///   when it was deleted.
    @discardableResult
    public func react(to id: Message.ID, with emoji: String?) async throws -> Message {
        let reacted = try await log.recordingFailure(to: "react to", id) {
            if let emoji, emoji.isEmpty || emoji.utf8.count > Event.maximumEmojiByteCount {
                throw MessagingError.invalidReaction
            }
            guard let message = try await store.loadMessage(id) else { throw MessagingError.messageNotFound }
            guard !message.isDeleted else { throw MessagingError.notEditable }
            let conversation = try await requireConversation(message.conversationID)
            let date = now()
            let event = Event(conversation: conversation, date: date, content: .reaction(id, emoji: emoji))
            let items = try sealedItems(for: event, to: conversation.participants, priority: .normal)
            let author = identity.fingerprint
            let reacted = try await store.update(id, in: message.conversationID, by: message.author) { message in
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

    /// Marks a conversation read up to and including a message, and, as the ``ReceiptPolicy`` allows, tells each
    /// author which of their messages were read.
    ///
    /// A request tells nobody: its read receipts go when the person accepts it, with ``acceptRequest(_:)``.
    ///
    /// - Returns: The messages this marked read, oldest first.
    /// - Throws: ``MessagingError/messageNotFound`` when the message isn't in the conversation.
    @discardableResult
    public func markRead(in conversationID: Conversation.ID, through message: Message.ID) async throws -> [Message] {
        let read = try await store.markRead(in: conversationID, through: message)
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
        var idsByAuthor: [Fingerprint: [String]] = [:]
        for message in read where !message.isDeleted {
            idsByAuthor[message.author, default: []].append(message.id.rawValue)
        }
        for (author, ids) in idsByAuthor {
            guard let person = conversation.participant(author) else {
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
        guard !recipients.isEmpty else { return [] }
        let bytes = try event.encoded()
        return try recipients.map { recipient in
            Outbox.Item(
                id: event.id,
                destination: recipient.destination,
                payload: try identity.seal(bytes, to: recipient),
                priority: priority,
                expirationDate: expirationDate
            )
        }
    }

    func requireConversation(_ id: Conversation.ID) async throws -> Conversation {
        guard let conversation = try await store.loadConversation(id) else { throw MessagingError.conversationNotFound }
        return conversation
    }

    /// The message with `id`, which this device sent and didn't delete.
    func requireOwnMessage(_ id: Message.ID) async throws -> Message {
        guard let message = try await store.loadMessage(id) else { throw MessagingError.messageNotFound }
        guard message.isOwnAndNotDeleted(by: identity.fingerprint) else { throw MessagingError.notEditable }
        return message
    }

    /// Changes the message with `id` this device sent with `change`, checking as it's written that it's still one
    /// this device sent and didn't delete.
    ///
    /// - Returns: The message as saved.
    private func updateOwnMessage(
        _ id: Message.ID,
        _ change: @escaping @Sendable (inout Message) -> Void
    ) async throws -> Message {
        let author = identity.fingerprint
        let updated = try await store.update(id, by: author) { message in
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
