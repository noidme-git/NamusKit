import Foundation
import NamusKitMessaging
import NamusKitUI

extension InboxModel {
    // MARK: Pins

    /// Pins a conversation to the top of the list, above those pinned before it.
    ///
    /// - Throws: ``InboxError/pinLimitReached`` when as many conversations as ``InboxPolicy/maximumPinnedCount`` are
    ///   pinned in the main list already, and ``InboxError/conversationNotFound`` when the inbox has no such
    ///   conversation.
    public func pin(_ id: Conversation.ID) async throws(InboxError) {
        try requireRow(id, doing: "pin")
        guard !content.preferences.pins.contains(id) else {
            log.debug("\(redacted: id) is pinned already: the pin does nothing")
            return
        }
        guard InboxCounts.shownPinCount(of: allRows) < policy.maximumPinnedCount else {
            log.warning("Didn't pin \(redacted: id): \(policy.maximumPinnedCount) conversations are pinned already")
            throw .pinLimitReached
        }
        changePreferences { $0.pin(id) }
        log.info("Pinned \(redacted: id)")
        await savePreferences()
    }

    /// Takes a conversation's pin off. Does nothing when it has none.
    public func unpin(_ id: Conversation.ID) async {
        guard mayHold({ $0.pins.contains(id) }) else {
            log.debug("\(redacted: id) isn't pinned: the unpin does nothing")
            return
        }
        changePreferences { $0.unpin(id) }
        log.info("Unpinned \(redacted: id)")
        await savePreferences()
    }

    // MARK: Mutes

    /// Mutes a conversation, for a while or until the person unmutes it, so its new messages don't alert them and its
    /// unread count shows in quiet colours.
    ///
    /// The conversation is muted in the message store, where notifications and other screens see it; the model
    /// unmutes it when the time is up, or as it starts again after that.
    ///
    /// - Parameters:
    ///   - id: The conversation.
    ///   - duration: How long the mute lasts, such as `.seconds(8 * 3600)`; nil, the default, until the person
    ///     unmutes it. A mute of no time ends at once.
    /// - Throws: ``InboxError/conversationNotFound`` when the store has no such conversation, and
    ///   ``InboxError/storageFailed`` when it couldn't save it.
    public func mute(_ id: Conversation.ID, for duration: Duration? = nil) async throws(InboxError) {
        try await updateConversation(id, doing: "mute") { $0.isMuted = true }
        let end = duration.map { now().addingTimeInterval(max($0, .zero).timeInterval) }
        changePreferences { $0.setMuteEnd(end, for: id) }
        muteEndListCounts[id] = end == nil ? nil : receivedListCount
        if let duration {
            log.info("Muted \(redacted: id) for \(duration)")
        } else {
            log.info("Muted \(redacted: id) until it's unmuted")
        }
        armMuteTimer()
        await savePreferences()
        if end.map({ $0 <= now() }) == true {
            await endDueMutes()
        }
    }

    /// Unmutes a conversation.
    ///
    /// - Throws: ``InboxError/conversationNotFound`` when the store has no such conversation, and
    ///   ``InboxError/storageFailed`` when it couldn't save it.
    public func unmute(_ id: Conversation.ID) async throws(InboxError) {
        try await updateConversation(id, doing: "unmute") { $0.isMuted = false }
        if mayHold({ $0.muteEnds[id] != nil }) {
            changePreferences { $0.setMuteEnd(nil, for: id) }
            armMuteTimer()
        }
        log.info("Unmuted \(redacted: id)")
        await savePreferences()
    }

    // MARK: Archive

    /// Archives a conversation: it leaves the main list for the archive, where new messages keep it, and loses its
    /// pin.
    ///
    /// - Throws: ``InboxError/conversationNotFound`` when the store has no such conversation, and
    ///   ``InboxError/storageFailed`` when it couldn't save it.
    public func archive(_ id: Conversation.ID) async throws(InboxError) {
        try await updateConversation(id, doing: "archive") { $0.isArchived = true }
        if mayHold({ $0.pins.contains(id) }) {
            changePreferences { $0.unpin(id) }
        }
        log.info("Archived \(redacted: id)")
        await savePreferences()
    }

    /// Takes a conversation out of the archive, back to the main list.
    ///
    /// - Throws: ``InboxError/conversationNotFound`` when the store has no such conversation, and
    ///   ``InboxError/storageFailed`` when it couldn't save it.
    public func unarchive(_ id: Conversation.ID) async throws(InboxError) {
        try await updateConversation(id, doing: "unarchive") { $0.isArchived = false }
        log.info("Unarchived \(redacted: id)")
    }

    // MARK: Read and unread

    /// Marks every message in a conversation read, and takes off the person's unread mark, without opening it.
    ///
    /// The store marks the messages read; no read receipt goes, as the person didn't see them. Opening the
    /// conversation is what sends receipts, from the conversation screen.
    ///
    /// - Throws: ``InboxError/conversationNotFound`` when the inbox has no such conversation, and
    ///   ``InboxError/storageFailed`` when the store couldn't mark its messages.
    public func markRead(_ id: Conversation.ID) async throws(InboxError) {
        let count = try await markMessagesRead(in: id)
        log.info("Marked \(redacted: id) read: \(count) messages")
        await savePreferences()
    }

    /// Marks a conversation unread, so it shows as unread until it's opened or marked read.
    ///
    /// - Throws: ``InboxError/conversationNotFound`` when the inbox has no such conversation.
    public func markUnread(_ id: Conversation.ID) async throws(InboxError) {
        try requireRow(id, doing: "mark unread")
        guard !content.preferences.unreadMarks.contains(id) else {
            log.debug("\(redacted: id) is marked unread already")
            return
        }
        changePreferences { $0.setUnreadMark(true, for: id) }
        log.info("Marked \(redacted: id) unread")
        await savePreferences()
    }

    /// Marks read every conversation of the main list that's unread, as ``markRead(_:)`` marks one.
    ///
    /// - Throws: The first error marking one of them gave, once every other one is marked.
    public func markAllRead() async throws(InboxError) {
        let unread = rows(matching: .all).filter(\.isUnread).map(\.id)
        var firstFailure: InboxError?
        var messageCount = 0
        for id in unread {
            do throws(InboxError) {
                messageCount += try await markMessagesRead(in: id)
            } catch {
                firstFailure = firstFailure ?? error
            }
        }
        log.info("Marked \(unread.count) conversations read: \(messageCount) messages")
        await savePreferences()
        if let firstFailure {
            throw firstFailure
        }
    }

    // MARK: Removing

    /// Removes a conversation and its messages from this device, with the person's pin, unread mark, mute end and
    /// folders for it. Others keep their copies.
    ///
    /// Leaving a group is the groups' business: remove a group's conversation once the person has left it, or its
    /// next message starts it again.
    ///
    /// - Throws: ``InboxError/storageFailed`` when the store couldn't remove it.
    public func removeConversation(_ id: Conversation.ID) async throws(InboxError) {
        do {
            if let messenger {
                try await messenger.removeConversation(id)
            } else {
                try await store.removeConversation(id)
            }
        } catch {
            log.error("Couldn't remove \(redacted: id): \(error)")
            throw .storageFailed
        }
        content.summaries.removeAll { $0.id == id }
        content.drafts[id] = nil
        content.presences[id] = nil
        replies.forget(id)
        if selection == id {
            selection = nil
        }
        changePreferences { $0.forget(id) }
        log.info("Removed \(redacted: id)")
        await savePreferences()
    }

    // MARK: What only the app knows

    /// Shows who is around in a conversation: the other person online, or someone composing.
    ///
    /// In a group, pass ``NamusKitUI/Presence/composing(_:)`` while a member is composing, and
    /// ``NamusKitUI/Presence/hidden`` once they stop; a group shows nothing else.
    public func setPresence(_ presence: Presence, for id: Conversation.ID) {
        guard (content.presences[id] ?? .hidden) != presence else { return }
        content.presences[id] = presence == .hidden ? nil : presence
        log.debug("The presence shown for \(redacted: id) changed")
        rebuild()
    }

    /// Shows the words the person left unsent in a conversation's composer in place of its last message; nil, or
    /// only white space, to show its last message again.
    public func setDraft(_ text: String?, for id: Conversation.ID) {
        let draft = text.flatMap(Excerpt.oneLine)
        guard content.drafts[id] != draft else { return }
        content.drafts[id] = draft
        log.debug("\(public: draft == nil ? "Cleared" : "Set") the draft shown for \(redacted: id)")
        rebuild()
    }

    // MARK: Helpers

    /// Whether the preferences may hold what `holds` looks for: they do, or the file isn't read yet, so they may once
    /// it is. A change that takes something off is kept until then, so it takes it off what the file holds too.
    func mayHold(_ holds: (InboxPreferences) -> Bool) -> Bool {
        !preferencesAreLoaded || holds(content.preferences)
    }

    /// Throws ``InboxError/conversationNotFound`` when the inbox lists no conversation `id`.
    func requireRow(_ id: Conversation.ID, doing action: String) throws(InboxError) {
        guard content.summaries.contains(where: { $0.id == id }) else {
            log.warning("Couldn't \(public: action) \(redacted: id): there's no such conversation")
            throw .conversationNotFound
        }
    }

    /// Changes a conversation the message store holds, as it holds it now, and shows the change at once.
    func updateConversation(
        _ id: Conversation.ID,
        doing action: String,
        _ change: (inout Conversation) -> Void
    ) async throws(InboxError) {
        let stored: Conversation?
        do {
            stored = try await store.loadConversation(id)
        } catch {
            log.error("Couldn't \(public: action) \(redacted: id): \(error)")
            throw .storageFailed
        }
        guard var conversation = stored else {
            log.warning("Couldn't \(public: action) \(redacted: id): there's no such conversation")
            throw .conversationNotFound
        }
        change(&conversation)
        do {
            try await store.save(conversation)
        } catch {
            log.error("Couldn't \(public: action) \(redacted: id): \(error)")
            throw .storageFailed
        }
        patchSummary(id) { $0.conversation = conversation }
    }

    /// Marks a conversation's messages read in the store and takes off its unread mark.
    ///
    /// - Returns: How many messages it marked.
    func markMessagesRead(in id: Conversation.ID) async throws(InboxError) -> Int {
        guard let summary = content.summaries.first(where: { $0.id == id }) else {
            log.warning("Couldn't mark \(redacted: id) read: there's no such conversation")
            throw .conversationNotFound
        }
        var count = 0
        if summary.unreadCount > 0 {
            do {
                if let latest = try await store.loadMessages(in: id, limit: 1).last {
                    count = try await store.markRead(in: id, through: latest.id).count
                }
            } catch {
                log.error("Couldn't mark \(redacted: id) read: \(error)")
                throw .storageFailed
            }
            patchSummary(id) { $0.unreadCount = 0 }
        }
        if mayHold({ $0.unreadMarks.contains(id) }) {
            changePreferences { $0.setUnreadMark(false, for: id) }
        }
        return count
    }
}
