import Foundation
import NamusKitChatUI
import NamusKitUI

extension InboxModel {
    // MARK: Pins

    /// Pins a conversation to the top of the list, above those pinned before it.
    ///
    /// An archived conversation isn't pinned: a pin never shows in the archive, and archiving takes one off.
    ///
    /// - Throws: ``InboxError/pinLimitReached`` when as many conversations as ``InboxPolicy/maximumPinnedCount`` are
    ///   pinned in the main list already, and ``InboxError/conversationNotFound`` when the inbox has no such
    ///   conversation.
    public func pin(_ id: ConversationRecord.ID) async throws(InboxError) {
        let summary = try requireSummary(id, doing: "pin")
        guard !content.preferences.pins.contains(id) else {
            log.debug("\(redacted: id) is pinned already: the pin does nothing")
            return
        }
        guard !summary.conversation.isArchived else {
            log.warning("Didn't pin \(redacted: id): it's archived")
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
    public func unpin(_ id: ConversationRecord.ID) async {
        guard mayHold({ $0.pins.contains(id) }) else {
            log.debug("\(redacted: id) isn't pinned: the unpin does nothing")
            return
        }
        changePreferences { $0.unpin(id) }
        log.info("Unpinned \(redacted: id)")
        await savePreferences()
    }

    // MARK: Mutes

    /// Mutes a conversation until the person unmutes it, so its new messages don't alert them and its unread count
    /// shows in quiet colours.
    ///
    /// The conversation is muted through the service, where notifications and other screens see it.
    ///
    /// - Throws: ``InboxError/conversationNotFound`` when the inbox has no such conversation, and
    ///   ``InboxError/storageFailed`` when the service couldn't mute it.
    public func mute(_ id: ConversationRecord.ID) async throws(InboxError) {
        try await updateConversation(id, doing: "mute") { try await $0.setMuted(true, for: id) } patch: {
            $0.isMuted = true
        }
        log.info("Muted \(redacted: id)")
    }

    /// Unmutes a conversation.
    ///
    /// - Throws: ``InboxError/conversationNotFound`` when the inbox has no such conversation, and
    ///   ``InboxError/storageFailed`` when the service couldn't unmute it.
    public func unmute(_ id: ConversationRecord.ID) async throws(InboxError) {
        try await updateConversation(id, doing: "unmute") { try await $0.setMuted(false, for: id) } patch: {
            $0.isMuted = false
        }
        log.info("Unmuted \(redacted: id)")
    }

    // MARK: Archive

    /// Archives a conversation: it leaves the main list for the archive, where new messages keep it, and loses its
    /// pin.
    ///
    /// - Throws: ``InboxError/conversationNotFound`` when the inbox has no such conversation, and
    ///   ``InboxError/storageFailed`` when the service couldn't archive it.
    public func archive(_ id: ConversationRecord.ID) async throws(InboxError) {
        try await updateConversation(id, doing: "archive") { try await $0.setArchived(true, for: id) } patch: {
            $0.conversation.isArchived = true
        }
        log.info("Archived \(redacted: id)")
    }

    /// Takes a conversation out of the archive, back to the main list.
    ///
    /// - Throws: ``InboxError/conversationNotFound`` when the inbox has no such conversation, and
    ///   ``InboxError/storageFailed`` when the service couldn't take it out.
    public func unarchive(_ id: ConversationRecord.ID) async throws(InboxError) {
        try await updateConversation(id, doing: "unarchive") { try await $0.setArchived(false, for: id) } patch: {
            $0.conversation.isArchived = false
        }
        log.info("Unarchived \(redacted: id)")
    }

    // MARK: Read and unread

    /// Marks every message in a conversation read, and takes off the person's unread mark, without opening it.
    ///
    /// The service marks them through the conversation's latest message, and sends read receipts as the app's policy
    /// allows, as if the person had read them in the conversation.
    ///
    /// - Throws: ``InboxError/conversationNotFound`` when the inbox has no such conversation, and
    ///   ``InboxError/storageFailed`` when the service couldn't mark its messages.
    public func markRead(_ id: ConversationRecord.ID) async throws(InboxError) {
        let count = try await markMessagesRead(in: id)
        rebuild()
        log.info("Marked \(redacted: id) read: \(count) messages")
        await savePreferences()
    }

    /// Marks a conversation unread, so it shows as unread until it's opened or marked read.
    ///
    /// - Throws: ``InboxError/conversationNotFound`` when the inbox has no such conversation.
    public func markUnread(_ id: ConversationRecord.ID) async throws(InboxError) {
        try requireSummary(id, doing: "mark unread")
        guard !content.preferences.unreadMarks.contains(id) else {
            log.debug("\(redacted: id) is marked unread already")
            return
        }
        changePreferences { $0.setUnreadMark(true, for: id) }
        log.info("Marked \(redacted: id) unread")
        await savePreferences()
    }

    /// Marks read every conversation of the main list that's unread, as ``markRead(_:)`` marks one, and makes the
    /// rows again once.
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
        rebuild()
        log.info("Marked \(unread.count) conversations read: \(messageCount) messages")
        await savePreferences()
        if let firstFailure {
            throw firstFailure
        }
    }

    // MARK: Removing

    /// Removes a conversation and its messages from this device, with the person's pin, unread mark and folders for
    /// it. Others keep their copies.
    ///
    /// Leaving a group is the groups' business: remove a group's conversation once the person has left it, or its
    /// next message starts it again.
    ///
    /// - Throws: ``InboxError/storageFailed`` when the service couldn't remove it.
    public func removeConversation(_ id: ConversationRecord.ID) async throws(InboxError) {
        do {
            try await service.removeConversation(id)
        } catch {
            log.error("Couldn't remove \(redacted: id): \(error)")
            throw .storageFailed
        }
        content.summaries.removeAll { $0.id == id }
        content.drafts[id] = nil
        content.presences[id] = nil
        replies.forget(id)
        content.replies.remove(id)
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
    /// ``NamusKitUI/Presence/hidden`` once they stop; a group shows nothing else. Only the conversation's own row is
    /// made again, so calling it as often as typing indicators arrive is cheap.
    public func setPresence(_ presence: Presence, for id: ConversationRecord.ID) {
        guard (content.presences[id] ?? .hidden) != presence else { return }
        content.presences[id] = presence == .hidden ? nil : presence
        log.debug("The presence shown for \(redacted: id) changed")
        rebuildRow(id)
    }

    /// Shows the words the person left unsent in a conversation's composer in place of its last message; nil, or
    /// only white space, to show its last message again. Only the conversation's own row is made again.
    public func setDraft(_ text: String?, for id: ConversationRecord.ID) {
        let draft = text.flatMap(Excerpt.oneLine)
        guard content.drafts[id] != draft else { return }
        content.drafts[id] = draft
        log.debug("\(public: draft == nil ? "Cleared" : "Set") the draft shown for \(redacted: id)")
        rebuildRow(id)
    }

    // MARK: Helpers

    /// Whether the preferences may hold what `holds` looks for: they do, or the file isn't read yet, so they may once
    /// it is. A change that takes something off is kept until then, so it takes it off what the file holds too.
    func mayHold(_ holds: (InboxPreferences) -> Bool) -> Bool {
        !preferencesAreLoaded || holds(content.preferences)
    }

    /// The summary of the conversation `id` the inbox lists.
    ///
    /// - Throws: ``InboxError/conversationNotFound`` when there's none.
    @discardableResult
    func requireSummary(
        _ id: ConversationRecord.ID,
        doing action: String
    ) throws(InboxError) -> ConversationRecord.Summary {
        guard let summary = content.summaries.first(where: { $0.id == id }) else {
            log.warning("Couldn't \(public: action) \(redacted: id): there's no such conversation")
            throw .conversationNotFound
        }
        return summary
    }

    /// Changes a conversation through the service, and shows the change at once, with what the preferences' rules
    /// make of it, such as an archived conversation's pin taken off; the service's next list confirms it.
    func updateConversation(
        _ id: ConversationRecord.ID,
        doing action: String,
        _ change: (any InboxService) async throws -> Void,
        patch: (inout ConversationRecord.Summary) -> Void
    ) async throws(InboxError) {
        try requireSummary(id, doing: action)
        do {
            try await change(service)
        } catch {
            log.error("Couldn't \(public: action) \(redacted: id): \(error)")
            throw .storageFailed
        }
        patchSummary(id, patch)
        await settle()
    }

    /// Marks a conversation's messages read and takes off its unread mark, without making the rows again.
    ///
    /// - Returns: How many messages it marked.
    func markMessagesRead(in id: ConversationRecord.ID) async throws(InboxError) -> Int {
        guard let summary = content.summaries.first(where: { $0.id == id }) else {
            log.warning("Couldn't mark \(redacted: id) read: there's no such conversation")
            throw .conversationNotFound
        }
        var count = 0
        if summary.unreadCount > 0 {
            do {
                if let latest = try await service.loadMessages(in: id, limit: 1).last {
                    count = try await service.markRead(through: latest.key).count
                }
            } catch {
                log.error("Couldn't mark \(redacted: id) read: \(error)")
                throw .storageFailed
            }
            patchSummary(id) { $0.unreadCount = 0 }
        }
        if mayHold({ $0.unreadMarks.contains(id) }) {
            editPreferences { $0.setUnreadMark(false, for: id) }
        }
        return count
    }
}
