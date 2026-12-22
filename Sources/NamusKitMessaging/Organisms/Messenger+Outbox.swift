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
    /// lets go of those taken out of their groups meanwhile. The outbox leaves those it holds as they are. A group
    /// this device left, or the membership no longer holds, is left as it is.
    ///
    /// The messages are read before the recipients, so none is checked against recipients older than it.
    func resumeQueuedMessages() async {
        do {
            var resumed = 0
            var recipientsByConversation: [Conversation.ID: [PublicIdentity]?] = [:]
            for message in try await store.loadUndeliveredMessages() {
                let recipients: [PublicIdentity]?
                if let known = recipientsByConversation[message.conversationID] {
                    recipients = known
                } else {
                    recipients = await knownRecipients(in: message.conversationID)
                    recipientsByConversation[message.conversationID] = recipients
                }
                guard let recipients else { continue }
                let kept = try await forgetTakenOut(in: message, keeping: Set(recipients.map(\.fingerprint))).message
                let queued = recipients.filter { kept.deliveryStates[$0.fingerprint] == .queued }
                guard !kept.isDeleted, !queued.isEmpty else { continue }
                for item in try sealedItems(for: Event(message: kept), to: queued, priority: .high) {
                    await outbox.add(item)
                }
                resumed += 1
            }
            log.debug("Handed the outbox \(resumed) queued messages again")
        } catch {
            log.error("Couldn't resume queued messages: \(error)")
        }
    }

    /// Everyone the conversation's messages go to now, or nil, with a line saying why, when that can't be known: the
    /// conversation or the group is gone, or this device left the group.
    private func knownRecipients(in conversationID: Conversation.ID) async -> [PublicIdentity]? {
        do {
            return try await requireRecipients(in: conversationID)
        } catch {
            log.write("""
                Left the messages of \(redacted: conversationID) that haven't reached everyone as they are: \(error)
                """, at: MessagingError.logLevel(of: error))
            return nil
        }
    }

    // MARK: Following the groups

    /// Acts on a change to a group's members: those taken out let go of its messages that haven't reached everyone,
    /// and the events held for the group are taken in, or held again, as it admits their senders now.
    ///
    /// The update may come late, behind later ones, so it only names the group: who's in it is read from the
    /// membership as it is now, never from the update.
    func groupChanged(_ group: String) async {
        var cancelled = 0
        do {
            // The messages before the members, so none is checked against members older than it: someone added since
            // a message went out isn't among those it went to. A group the membership doesn't hold any more is left
            // as it is.
            let undelivered = try await store.loadUndeliveredMessages(in: .group(group))
            if !undelivered.isEmpty, let members = try await groups?.members(of: group) {
                let kept = Set(members.map(\.fingerprint))
                for message in undelivered {
                    cancelled += try await forgetTakenOut(in: message, keeping: kept).cancelled
                }
            }
        } catch {
            log.error("Couldn't let go of those taken out of group \(redacted: group): \(error)")
        }
        let released = await releaseHeldEvents(for: group)
        log.info("""
            Group \(redacted: group) changed: cancelled \(cancelled) items to former members, released \(released) \
            held events
            """)
    }

    /// Lets go of everyone but `members` in `message`, sent from here: its copies for them leave the outbox, and
    /// their states leave it, so they no longer hold back the state it shows, what ``resend(_:)`` sends again, or
    /// what ``start()`` hands the outbox again.
    ///
    /// - Returns: The message as stored now, and how many of its copies left the outbox.
    private func forgetTakenOut(
        in message: Message,
        keeping members: Set<Fingerprint>
    ) async throws -> (message: Message, cancelled: Int) {
        let takenOut = Set(message.deliveryStates.keys.filter { !members.contains($0) })
        guard message.direction == .outgoing, !takenOut.isEmpty else { return (message, 0) }
        let cancelled = await cancelUndelivered(message, for: takenOut)
        let updated = try await store.update(message.id, in: message.conversationID, by: message.author) { message in
            let before = message.deliveryStates.count
            message.deliveryStates = message.deliveryStates.filter { !takenOut.contains($0.key) }
            return message.deliveryStates.count != before
        }
        log.debug("""
            Let go of \(takenOut.count) taken out of \(redacted: message.conversationID) in \(redacted: message.id)
            """)
        return (updated ?? message, cancelled)
    }

    /// Takes a message sent from here out of the outbox for each recipient it hasn't reached, or only for those of
    /// them in `recipients`.
    ///
    /// - Returns: How many copies left the outbox.
    @discardableResult
    func cancelUndelivered(_ message: Message, for recipients: Set<Fingerprint>? = nil) async -> Int {
        guard message.direction == .outgoing else { return 0 }
        var cancelled = 0
        for (recipient, state) in message.deliveryStates
        where state < .delivered && recipients?.contains(recipient) != false {
            await outbox.cancel(message.id.rawValue, to: recipient.destination)
            cancelled += 1
        }
        log.debug("Took message \(redacted: message.id) out of the outbox for \(cancelled) participants")
        return cancelled
    }
}
