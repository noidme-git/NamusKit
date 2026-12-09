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

    /// Hands the outbox again the messages stored as queued, in case the last run stopped before it added them. The
    /// outbox leaves those it holds as they are.
    func resumeQueuedMessages() async {
        do {
            var resumed = 0
            for message in try await store.loadUndeliveredMessages() where !message.isDeleted {
                guard let conversation = try await store.loadConversation(message.conversationID) else { continue }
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

    /// Takes a message sent from here out of the outbox for each participant it hasn't reached.
    func cancelUndelivered(_ message: Message) async {
        guard message.direction == .outgoing else { return }
        var cancelled = 0
        for (participant, state) in message.deliveryStates where state < .delivered {
            await outbox.cancel(message.id.rawValue, to: participant.destination)
            cancelled += 1
        }
        log.debug("Took message \(redacted: message.id) out of the outbox for \(cancelled) participants")
    }
}
