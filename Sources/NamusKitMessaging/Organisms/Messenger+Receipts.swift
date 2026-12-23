import Foundation
import NamusKitIdentity
import NamusKitSync

extension Messenger {
    // MARK: Receipts

    /// Counts a receipt from `sender` for the events with `ids`: in the store, for this device's own messages, and in
    /// the outbox.
    func receiveReceipt(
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

    /// Answers an event with a delivery receipt, unless it's a receipt itself, or the conversation it's filed in,
    /// `conversationID`, is a request: as the store holds it, or, when the store doesn't, as it would start (see
    /// ``MessageStore/isRequest(_:heldAsRequest:)``).
    ///
    /// - Returns: Whether it answered.
    @discardableResult
    func acknowledge(
        _ event: Event,
        from sender: PublicIdentity,
        decision: SenderDecision,
        in conversationID: Conversation.ID
    ) async -> Bool {
        guard event.isAcknowledged else { return false }
        let isHeldAsRequest = decision == .holdAsRequest
        let isRequest = (try? await store.isRequest(conversationID, heldAsRequest: isHeldAsRequest)) ?? isHeldAsRequest
        guard !isRequest else {
            log.debug("Not answering \(redacted: event.id): the conversation is a request")
            return false
        }
        await sendReceipt(.delivered, for: [event.id], to: sender)
        return true
    }
}
