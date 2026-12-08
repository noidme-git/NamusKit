import Foundation
import NamusKitIdentity
import NamusKitSync

extension Messenger {
    /// Takes in data sealed to this device's identity: a message, a change to one, or receipts, from whichever
    /// transport carried it.
    ///
    /// The sealing proves who sent it. A message lands in the conversation with its sender, started if it's their
    /// first, or in the group it names, whose participant they must be. Its sent date is the sender's, unless their
    /// clock ran ahead of this device's, when it's the time it arrived. Everything but a receipt is answered with a
    /// delivery receipt, copies that arrive twice included, since the sender may still be waiting for one.
    ///
    /// Only a message's author can edit or delete it, and of two changes to one message, the later one counts. A
    /// change that comes before its message is kept, and applied when the message comes. Receipts count only from
    /// the participants a message went to; while this device sends no read receipts and its ``ReceiptPolicy`` is
    /// reciprocal, a read receipt counts as delivered.
    ///
    /// - Parameter sealedData: What a transport delivered.
    /// - Returns: What arrived, and what it changed.
    /// - Throws: NamusKitIdentity's `IdentityError` when the data doesn't open; ``MessagingError/unsupportedVersion``
    ///   or ``MessagingError/malformedPayload`` when what it holds can't be read; ``MessagingError/conversationNotFound``
    ///   for a group the store doesn't hold, so create a group's conversation before its messages can come;
    ///   ``MessagingError/notParticipant`` when the sender isn't in the group; and ``MessagingError/notEditable`` for a
    ///   change to a message someone else wrote.
    @discardableResult
    public func receive(_ sealedData: Data) async throws -> Received {
        let (bytes, sender) = try identity.open(sealedData)
        let event = try Event(decoding: bytes)
        let received = try await handle(event, from: sender)
        log.debug("Received \(redacted: event.id) from \(redacted: sender.fingerprint)")
        return received
    }

    /// Acts on an event that opened and decoded.
    private func handle(_ event: Event, from sender: PublicIdentity) async throws -> Received {
        let key = EventKey(sender: sender.fingerprint, id: event.id)
        if case .receipt = event.content {
            // Receipts are safe to count twice: the merge drops what changes nothing.
        } else if receivedEvents.contains(key) {
            await acknowledge(event, from: sender)
            return .duplicate
        }
        let received: Received
        switch event.content {
        case .message(let body, let replyTo):
            received = try await receiveMessage(event, body: body, replyTo: replyTo, from: sender)
        case .edit, .deletion, .reaction:
            received = try await receiveChange(event, from: sender)
        case .receipt(let receipt, let ids):
            return try await receiveReceipt(receipt, for: ids, from: sender)
        case .unknown:
            received = .unknown
        }
        receivedEvents.insert(key)
        await acknowledge(event, from: sender)
        return received
    }

    // MARK: Messages

    private func receiveMessage(
        _ event: Event,
        body: Message.Body,
        replyTo: Message.ID?,
        from sender: PublicIdentity
    ) async throws -> Received {
        let conversationID = try await conversationID(for: event, from: sender, creating: true)
        guard let id = Message.ID(validating: event.id) else { throw MessagingError.malformedPayload }
        let message = Message(
            id: id,
            conversationID: conversationID,
            author: sender.fingerprint,
            direction: .incoming,
            sentDate: min(event.date, now()),
            body: body,
            replyTo: replyTo,
            isRead: false
        )
        guard try await store.add(message) else { return .duplicate }
        var latest = message
        for pending in takePendingChanges(for: id) {
            if case .change(let changed)? = try? await apply(pending.event, from: pending.sender) {
                latest = changed
            }
        }
        return .message(latest)
    }

    // MARK: Changes

    private func receiveChange(_ event: Event, from sender: PublicIdentity) async throws -> Received {
        let target: Message.ID
        switch event.content {
        case .edit(let id, _), .deletion(let id), .reaction(let id, _): target = id
        default: return .unknown
        }
        guard try await store.loadMessage(target) != nil else {
            // Checked now, so a change from someone who isn't in the group isn't kept either.
            _ = try await conversationID(for: event, from: sender, creating: false)
            keepPendingChange(event, from: sender, for: target)
            return .pending
        }
        return try await apply(event, from: sender)
    }

    /// Applies an edit, a deletion or a reaction to the message the store holds.
    private func apply(_ event: Event, from sender: PublicIdentity) async throws -> Received {
        let conversationID = try await conversationID(for: event, from: sender, creating: false)
        let author = sender.fingerprint
        let date = min(event.date, now())
        let change: @Sendable (inout Message) throws -> Bool
        let target: Message.ID
        switch event.content {
        case .edit(let id, let text):
            target = id
            change = { message in
                guard message.conversationID == conversationID, message.author == author, message.direction == .incoming
                else { throw MessagingError.notEditable }
                guard !message.isDeleted, message.editDate.map({ $0 < date }) ?? true else { return false }
                message.body.text = text
                message.editDate = date
                return true
            }
        case .deletion(let id):
            target = id
            change = { message in
                guard message.conversationID == conversationID, message.author == author, message.direction == .incoming
                else { throw MessagingError.notEditable }
                guard !message.isDeleted else { return false }
                message.markDeleted()
                return true
            }
        case .reaction(let id, let emoji):
            target = id
            change = { message in
                guard message.conversationID == conversationID else { throw MessagingError.notParticipant }
                guard !message.isDeleted else { return false }
                return message.setReaction(emoji, by: author, at: date)
            }
        default:
            return .unknown
        }
        guard let changed = try await store.update(target, change) else { return .duplicate }
        return .change(changed)
    }

    /// Keeps a change to a message that hasn't arrived, forgetting the oldest kept when there are too many.
    private func keepPendingChange(_ event: Event, from sender: PublicIdentity, for target: Message.ID) {
        if pendingChanges[target] == nil {
            pendingOrder.append(target)
            if pendingOrder.count > Self.maximumPendingMessages {
                pendingChanges[pendingOrder.removeFirst()] = nil
            }
        }
        pendingChanges[target, default: []].append((event, sender))
    }

    /// The changes kept for `target`, oldest first, which are forgotten.
    private func takePendingChanges(for target: Message.ID) -> [(event: Event, sender: PublicIdentity)] {
        guard let changes = pendingChanges.removeValue(forKey: target) else { return [] }
        pendingOrder.removeAll { $0 == target }
        return changes
    }

    // MARK: Receipts

    private func receiveReceipt(_ receipt: Outbox.Receipt, for ids: [String], from sender: PublicIdentity) async throws -> Received {
        let counted: Outbox.Receipt = receipt == .read && !receiptPolicy.countsReadReceipts ? .delivered : receipt
        let state: DeliveryState = counted == .read ? .read : .delivered
        let participant = sender.fingerprint
        var changed: [Message] = []
        for id in ids {
            await outbox.acknowledge(id, from: sender.destination, as: counted)
            guard let messageID = Message.ID(validating: id) else { continue }
            let message = try await store.update(messageID) { message in
                message.mergeDeliveryState(state, for: participant)
            }
            if let message {
                changed.append(message)
            }
        }
        return .receipts(changed)
    }

    /// Answers an event with a delivery receipt, unless it's a receipt itself.
    private func acknowledge(_ event: Event, from sender: PublicIdentity) async {
        guard event.isAcknowledged else { return }
        await sendReceipt(.delivered, for: [event.id], to: sender)
    }

    // MARK: Conversations

    /// The conversation an event from `sender` belongs in: the one with them, or the group it names, whose
    /// participant they must be.
    ///
    /// - Parameter creating: Whether to add the conversation with the sender to the store when it isn't there.
    private func conversationID(for event: Event, from sender: PublicIdentity, creating: Bool) async throws -> Conversation.ID {
        guard let group = event.group else {
            let id = Conversation.ID.direct(sender.fingerprint)
            if creating {
                _ = try await conversation(with: sender)
            }
            return id
        }
        guard let conversation = try await store.loadConversation(.group(group)) else {
            throw MessagingError.conversationNotFound
        }
        guard conversation.participant(sender.fingerprint) != nil else { throw MessagingError.notParticipant }
        return conversation.id
    }
}
