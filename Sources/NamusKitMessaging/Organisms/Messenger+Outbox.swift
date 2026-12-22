import Foundation
import NamusKitIdentity
import NamusKitSync

extension Messenger {
    // MARK: Following the outbox

    /// Records an outbox update in the participant's delivery state; a receipt this messenger sent leaves the
    /// outbox once a transport took it.
    func apply(_ update: Outbox.Update) async {
        let key = ItemKey(id: update.id, destination: update.destination)
        if receiptItems.contains(key) {
            switch update.state {
            case .queued, .sending:
                return
            case .accepted:
                receiptItems.remove(key)
                await outbox.cancel(update.id, to: update.destination)
                log.debug("""
                    A transport took receipt \(redacted: update.id) to \(redacted: update.destination): it leaves the \
                    outbox
                    """)
            case .failed:
                receiptItems.remove(key)
                log.warning("""
                    Receipt \(redacted: update.id) to \(redacted: update.destination) \(public: update.state.logName): \
                    the sender's outbox sends its message again
                    """)
            case .delivered, .read:
                receiptItems.remove(key)
            }
            return
        }
        guard let participant = try? Fingerprint(hexEncoded: update.destination),
              let id = Message.ID(rawValue: update.id)
        else {
            log.debug("An outbox update for \(redacted: update.id) that isn't this messenger's: ignored")
            return
        }
        do {
            let changed = try await store.update(id, by: identity.fingerprint) { message in
                message.mergeDeliveryState(update.state, for: participant)
            }
            log.debug("""
                Message \(redacted: id) to \(redacted: participant) is \(public: update.state.logName): changed \
                \(changed != nil)
                """)
        } catch {
            log.error("Couldn't record the state of \(redacted: update.id): \(error)")
        }
    }

    /// Hands the outbox again the messages stored as queued, in case the last run stopped before it added them, and
    /// lets go of those taken out of their conversations meanwhile. The outbox leaves those it holds as they are.
    func resumeQueuedMessages() async {
        do {
            var resumed = 0
            for stored in try await store.loadUndeliveredMessages() {
                guard let conversation = try await store.loadConversation(stored.conversationID) else { continue }
                let message = try await forgetTakenOut(of: conversation, in: stored)
                guard !message.isDeleted else { continue }
                let queued = conversation.participants.filter { message.deliveryStates[$0.fingerprint] == .queued }
                guard !queued.isEmpty else { continue }
                let event = Event(message: message, in: conversation)
                for item in try sealedItems(for: event, to: queued, priority: .high) {
                    await outbox.add(item)
                }
                resumed += 1
            }
            log.debug("Handed the outbox \(resumed) queued messages again")
        } catch {
            log.error("Couldn't resume queued messages: \(error)")
        }
    }

    /// Lets go of those no longer in `conversation`, now that it was saved, in its messages that haven't reached
    /// everyone.
    func forgetTakenOut(of conversation: Conversation) async {
        do {
            var changed = 0
            for message in try await store.loadUndeliveredMessages(in: conversation.id) {
                let settled = try await forgetTakenOut(of: conversation, in: message)
                changed += settled == message ? 0 : 1
            }
            log.debug("""
                Let go of those taken out of \(redacted: conversation.id) in \(changed) messages that haven't reached \
                everyone
                """)
        } catch {
            log.error("Couldn't let go of those taken out of \(redacted: conversation.id): \(error)")
        }
    }

    /// Lets go of those no longer in `conversation` in `message`, sent from here: its copies for them leave the
    /// outbox, and their states leave it, so they no longer hold back the state it shows, what ``resend(_:)`` sends
    /// again, or what ``start()`` hands the outbox again.
    ///
    /// - Returns: The message as stored now.
    private func forgetTakenOut(of conversation: Conversation, in message: Message) async throws -> Message {
        let members = Set(conversation.participants.map(\.fingerprint))
        let takenOut = Set(message.deliveryStates.keys.filter { !members.contains($0) })
        guard message.direction == .outgoing, !takenOut.isEmpty else { return message }
        await cancelUndelivered(message, for: takenOut)
        let updated = try await store.update(message.id, in: message.conversationID, by: message.author) { message in
            let before = message.deliveryStates.count
            message.deliveryStates = message.deliveryStates.filter { !takenOut.contains($0.key) }
            return message.deliveryStates.count != before
        }
        log.debug("Let go of \(takenOut.count) taken out of \(redacted: conversation.id) in \(redacted: message.id)")
        return updated ?? message
    }

    /// Takes a message sent from here out of the outbox for each participant it hasn't reached, or only for those
    /// of them in `participants`.
    func cancelUndelivered(_ message: Message, for participants: Set<Fingerprint>? = nil) async {
        guard message.direction == .outgoing else { return }
        var cancelled = 0
        for (participant, state) in message.deliveryStates
        where state < .delivered && participants?.contains(participant) != false {
            await outbox.cancel(message.id.rawValue, to: participant.destination)
            cancelled += 1
        }
        log.debug("Took message \(redacted: message.id) out of the outbox for \(cancelled) participants")
    }
}
