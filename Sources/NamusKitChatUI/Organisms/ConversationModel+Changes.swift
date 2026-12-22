import Foundation
import NamusKitCore

extension ConversationModel {
    // MARK: Following

    /// What opening read: the conversation, its latest page, how many it asked for, and how many are unread.
    struct Opening {
        var conversation: ConversationRecord
        var page: [MessageRecord]
        var limit: Int
        var unreadCount: Int
    }

    /// Reads the conversation, how many of its messages are unread, and its latest page with the unread ones; nil
    /// when there's no such conversation.
    func readLatest() async throws -> Opening? {
        guard let conversation = try await service.loadConversation(conversationID) else { return nil }
        let unreadCount = try await service.unreadCount(in: conversationID)
        let limit = pageSize + min(max(unreadCount, 0), Self.maximumUnreadAtOpen)
        let page = try await service.loadMessages(in: conversationID, before: nil, limit: limit)
        return Opening(conversation: conversation, page: page, limit: limit, unreadCount: unreadCount)
    }

    /// Follows `changes` while `session` lasts.
    func follow(_ changes: AsyncStream<ConversationRecord.Change>, in session: Int) {
        tasks.run(.following, Task { [weak self] in
            for await change in changes {
                guard let self, self.session == session else { return }
                self.apply(change)
            }
        })
    }

    /// Shows a change to the conversation.
    func apply(_ change: ConversationRecord.Change) {
        switch change {
        case .conversationSaved(let saved):
            guard saved.id == conversationID else { return }
            conversation = saved
            log.debug("The conversation changed: a request \(saved.isRequest)")
            rebuildTimeline()
        case .conversationRemoved:
            closeRemovedConversation()
        case .messagesSaved(let saved):
            show(saved)
        case .messagesRemoved(let keys):
            hide(keys)
        }
    }

    /// Shows messages saved in the conversation: new ones in their place, and changes to those shown or quoted.
    ///
    /// A message beyond those shown, or one a reply quotes that's being looked up, is held while older history is
    /// read, so the older copy the read brings doesn't show.
    private func show(_ saved: [MessageRecord]) {
        var added: [MessageRecord] = []
        var changed = false
        var held = 0
        for message in saved where message.key.conversationID == conversationID {
            if let quoted = quotedMessages[message.key.id], quoted.key == message.key, quoted != message {
                quotedMessages[message.key.id] = message
                changed = true
            }
            let placement = place(message)
            if isReadingHistory, placement == .beforeShown || pendingQuotes.contains(message.key.id) {
                heldChanges.save(message)
                held += 1
            }
            switch placement {
            case .added:
                added.append(message)
                changed = true
            case .replaced:
                changed = true
            case .unchanged, .beforeShown:
                break
            case .sameIdentifier:
                log.warning("""
                    A second message \(redacted: message.key.id) from another author: the one shown stays, as the \
                    store keeps it
                    """)
            }
        }
        for message in added where message.direction == .incoming {
            endComposing(by: message.key.author, because: "a message from them arrived")
        }
        log.debug("Showed \(saved.count) saved messages: \(added.count) new, a change \(changed)")
        if held > 0 {
            log.debug("Held \(held) changes to messages beyond those shown until the read under way ends")
        }
        guard changed else { return }
        // Marked pending before the timeline shows the new replies, so none shows its quote unavailable meanwhile.
        let wanted = quotedIDs(in: added)
        beginQuoteLookup(wanted)
        rebuildTimeline()
        lookUpQuotesInBackground(wanted)
    }

    /// Where ``place(_:)`` put a message.
    enum Placement {
        /// Among those shown, by its sent date.
        case added
        /// Over the copy shown, which it changes.
        case replaced
        /// Nowhere: the copy shown is the same.
        case unchanged
        /// Nowhere: it's older than those shown, and older ones haven't been read yet.
        case beforeShown
        /// Nowhere: another author's message with its identifier is shown.
        case sameIdentifier
    }

    /// Puts `message` among those shown, in history order, or over its copy.
    private func place(_ message: MessageRecord) -> Placement {
        if let index = messages.firstIndex(where: { $0.key.id == message.key.id }) {
            guard messages[index].key == message.key else { return .sameIdentifier }
            guard messages[index] != message else { return .unchanged }
            messages[index] = message
            return .replaced
        }
        if hasOlderMessages, let oldest = messages.first, message.sentDate < oldest.sentDate {
            return .beforeShown
        }
        let index = messages.lastIndex { $0.sentDate <= message.sentDate }.map { $0 + 1 } ?? messages.startIndex
        messages.insert(message, at: index)
        return .added
    }

    /// Takes removed messages out of the timeline, and ends a reply to or an edit of one of them.
    ///
    /// While older history is read, the removals are held too, so a page or a quote read before them doesn't bring
    /// them back.
    private func hide(_ keys: [MessageRecord.Key]) {
        let removed = Set(keys.filter { $0.conversationID == conversationID })
        if isReadingHistory {
            heldChanges.remove(removed)
            log.debug("Held \(removed.count) removals until the read under way ends")
        }
        let shownCount = messages.count
        messages.removeAll { removed.contains($0.key) }
        // A removed original is gone for good: its replies' quotes show as unavailable, and no page reaches it.
        for key in removed where removeQuoted(key) || failedQuoteLookups.remove(key.id) != nil {
            missingQuotes.insert(key.id)
        }
        if let firstUnread = unreadDivider?.firstUnread, removed.contains(firstUnread) {
            unreadDivider = nil
        }
        if let target = composerMode.messageKey, removed.contains(target) {
            endReplyOrEdit()
            log.notice("The message the composer was about was removed: the reply or edit ends")
        }
        log.debug("Took \(shownCount - messages.count) removed messages out of the timeline")
        rebuildTimeline()
    }

    /// Forgets the quoted message with `key`, if it's the one kept for its identifier.
    ///
    /// - Returns: Whether it was.
    private func removeQuoted(_ key: MessageRecord.Key) -> Bool {
        guard quotedMessages[key.id]?.key == key else { return false }
        quotedMessages[key.id] = nil
        return true
    }

    /// Closes a conversation removed while it showed.
    private func closeRemovedConversation() {
        forgetShownConversation()
        phase = .missing
        if composerMode != .newMessage {
            endReplyOrEdit()
        }
        log.notice("Conversation \(redacted: conversationID) was removed while it showed")
    }
}
