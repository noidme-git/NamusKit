import Foundation
import NamusKitCore
import NamusKitMessaging

extension ConversationModel {
    // MARK: Older messages

    /// The most pages ``loadOlderMessages(through:)`` reads for one message.
    static let maximumPagesPerJump = 20

    /// Reads the page of history before the oldest message shown, as the person scrolls up, and shows it above.
    ///
    /// Does nothing while the model isn't open, while a page is being read, or once there are no older messages.
    public func loadOlderMessages() async {
        _ = await readOlderPage()
    }

    /// Reads older pages until the timeline shows the message with `id`, as for jumping to the message a reply
    /// quotes, for at most 20 pages.
    ///
    /// - Returns: Whether the timeline shows the message.
    @discardableResult
    public func loadOlderMessages(through id: Message.ID) async -> Bool {
        var pages = 0
        while message(id) == nil {
            if let quoted = quotedMessages[id], let oldest = messages.first, quoted.sentDate > oldest.sentDate {
                log.debug("Message \(redacted: id) is no longer among those shown: no page reaches it")
                return false
            }
            guard pages < Self.maximumPagesPerJump else {
                log.warning("Message \(redacted: id) is more than \(pages) pages back: stopped reading")
                return false
            }
            guard await readOlderPage() else {
                log.debug("Message \(redacted: id) isn't in the conversation's history as read")
                return false
            }
            pages += 1
        }
        log.info("Showing message \(redacted: id), \(pages) pages back")
        return true
    }

    /// Reads the page before the oldest message shown.
    ///
    /// - Returns: Whether a page was read.
    private func readOlderPage() async -> Bool {
        guard phase == .ready else {
            log.debug("Not open: no older messages read")
            return false
        }
        guard hasOlderMessages, let oldest = messages.first else {
            log.debug("No older messages to read")
            return false
        }
        guard !isLoadingOlderMessages else {
            log.debug("Reading older messages already")
            return false
        }
        let session = session
        isLoadingOlderMessages = true
        log.debug("Reading older messages of \(redacted: conversationID)")
        do {
            let page = try await service.loadMessages(in: conversationID, before: oldest.id, limit: pageSize)
            guard session == self.session else { return false }
            let shown = Set(messages.map(\.id))
            let older = deduplicated(page).filter { !shown.contains($0.id) }
            await lookUpQuotes(quotedIDs(in: older), in: session)
            guard session == self.session else { return false }
            messages.insert(contentsOf: older, at: messages.startIndex)
            hasOlderMessages = page.count >= pageSize
            isLoadingOlderMessages = false
            rebuildTimeline()
            log.info("Read \(older.count) older messages of \(redacted: conversationID), more \(hasOlderMessages)")
            return true
        } catch {
            guard session == self.session else { return false }
            isLoadingOlderMessages = false
            report(.loadOlderMessages, error)
            log.error("Couldn't read older messages of \(redacted: conversationID): \(error)")
            return false
        }
    }

    // MARK: Quotes

    /// The messages `messages` reply to that the model neither shows, holds, looks up now, nor found missing.
    func quotedIDs(in messages: some Sequence<Message>) -> Set<Message.ID> {
        var wanted: Set<Message.ID> = []
        for message in messages where !message.isDeleted {
            guard let id = message.inReplyTo,
                  quotedMessages[id] == nil,
                  !pendingQuotes.contains(id),
                  !missingQuotes.contains(id),
                  self.message(id) == nil
            else { continue }
            wanted.insert(id)
        }
        return wanted
    }

    /// Looks up the messages with `ids` that replies quote, keeping those in this conversation, and shows them in the
    /// replies' quotes once `session` is still the model's.
    func lookUpQuotes(_ ids: Set<Message.ID>, in session: Int) async {
        guard !ids.isEmpty else { return }
        pendingQuotes.formUnion(ids)
        do {
            let found = try await service.loadMessages(Array(ids))
            guard session == self.session else { return }
            for message in found where ids.contains(message.id) && message.conversationID == conversationID {
                if quotedMessages[message.id] == nil {
                    quotedMessages[message.id] = message
                }
            }
            let missing = ids.filter { quotedMessages[$0] == nil && message($0) == nil }
            missingQuotes.formUnion(missing)
            log.debug("Looked up \(ids.count) quoted messages: \(ids.count - missing.count) found")
        } catch {
            guard session == self.session else { return }
            missingQuotes.formUnion(ids)
            log.warning("Couldn't look up \(ids.count) quoted messages: their quotes show as unavailable: \(error)")
        }
        pendingQuotes.subtract(ids)
        if phase == .ready {
            rebuildTimeline()
        }
    }

    // MARK: Read marks

    /// Marks the conversation read up to and including the message with `id`, as the person has seen it, and sends
    /// read receipts as the service's policy allows.
    ///
    /// Call it as messages come into view while the app is active. Nothing is sent when nothing from others is
    /// unread up to there; a mark asked for while one is on its way is sent after it, for the latest message asked.
    /// A failure is logged, not shown: the next mark covers the same messages.
    public func markRead(through id: Message.ID) async {
        guard phase == .ready else {
            log.debug("Not open: nothing marked read")
            return
        }
        guard hasUnread(through: id) else {
            log.debug("Nothing unread through \(redacted: id): no read mark")
            return
        }
        guard !isMarkingRead else {
            if nextReadTarget.map({ isLater(id, than: $0) }) ?? true {
                nextReadTarget = id
            }
            log.debug("A read mark is on its way: the next goes through \(redacted: id)")
            return
        }
        let session = session
        isMarkingRead = true
        var target: Message.ID? = id
        while let through = target, session == self.session {
            target = nil
            do {
                let read = try await service.markRead(in: conversationID, through: through)
                log.info("Marked \(read.count) messages of \(redacted: conversationID) read")
            } catch {
                log.error("Couldn't mark messages of \(redacted: conversationID) read: \(error)")
            }
            guard session == self.session else { return }
            if let next = nextReadTarget {
                nextReadTarget = nil
                target = hasUnread(through: next) ? next : nil
            }
        }
        isMarkingRead = false
    }

    /// Marks every message shown read, as when the person reached the newest.
    public func markAllRead() async {
        guard let newest = messages.last else {
            log.debug("No messages: nothing marked read")
            return
        }
        await markRead(through: newest.id)
    }

    /// Whether a message from someone else is unread, shown up to and including the message with `id`.
    private func hasUnread(through id: Message.ID) -> Bool {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return false }
        return messages[...index].contains { $0.direction == .incoming && !$0.isRead && !$0.isDeleted }
    }

    /// Whether the message with `id` comes after the one with `other` among those shown.
    private func isLater(_ id: Message.ID, than other: Message.ID) -> Bool {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return false }
        guard let otherIndex = messages.firstIndex(where: { $0.id == other }) else { return true }
        return index > otherIndex
    }
}
