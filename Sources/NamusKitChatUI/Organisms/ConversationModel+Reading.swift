import Foundation
import NamusKitCore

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

    /// Reads older pages until the timeline shows the message with `key`, as for jumping to the message a reply
    /// quotes, its ``MessageItem/inReplyTo``, for at most 20 pages.
    ///
    /// A message that isn't in the conversation, as one removed since its reply quoted it, reads no page.
    ///
    /// - Returns: Whether the timeline shows the message.
    @discardableResult
    public func loadOlderMessages(through key: MessageRecord.Key) async -> Bool {
        var pages = 0
        while message(key) == nil {
            if missingQuotes.contains(key.id) {
                log.debug("Message \(redacted: key) isn't in the conversation: no page reaches it")
                return false
            }
            if let quoted = quotedMessages[key.id], quoted.key == key, let oldest = messages.first,
               quoted.sentDate > oldest.sentDate {
                log.debug("Message \(redacted: key) is no longer among those shown: no page reaches it")
                return false
            }
            guard pages < Self.maximumPagesPerJump else {
                log.warning("Message \(redacted: key) is more than \(pages) pages back: stopped reading")
                return false
            }
            guard await readOlderPage() else {
                log.debug("Message \(redacted: key) isn't in the conversation's history as read")
                return false
            }
            pages += 1
        }
        log.info("Showing message \(redacted: key), \(pages) pages back")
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
            let page = try await service.loadMessages(in: conversationID, before: oldest.key, limit: pageSize)
            guard session == self.session else { return false }
            let read = deduplicated(page)
            let hasMore = page.count >= pageSize
            guard await lookUpQuotes(quotedIDs(in: read), in: session) else { return false }
            let placed = moveShownMessages(into: read)
            // Changes that came while the page and its quotes were read are newer than the copies read.
            let held = heldChanges.count
            let older = heldChanges.applied(to: placed, excluding: Set(messages.map(\.key.id)), reachesStart: !hasMore)
            messages.insert(contentsOf: older, at: messages.startIndex)
            hasOlderMessages = hasMore
            isLoadingOlderMessages = false
            // Replies among messages that arrived during the read still need their quotes.
            let wanted = quotedIDs(in: older)
            beginQuoteLookup(wanted)
            releaseHeldChangesOnceRead()
            rebuildTimeline()
            lookUpQuotesInBackground(wanted)
            if held > 0 {
                log.debug("Laid \(held) changes that came while reading over the older messages read")
            }
            log.info("Read \(older.count) older messages of \(redacted: conversationID), more \(hasOlderMessages)")
            return true
        } catch {
            guard session == self.session else { return false }
            isLoadingOlderMessages = false
            releaseHeldChangesOnceRead()
            report(.loadOlderMessages, error)
            log.error("Couldn't read older messages of \(redacted: conversationID): \(error)")
            return false
        }
    }

    /// Moves the messages shown that `page` holds too out of those shown, to their place in it, at the copy shown.
    ///
    /// The store orders messages sent at one moment as it saved them, but a message arriving among those shown is
    /// placed by its sent date alone: one sent at the same moment as the oldest shown goes after it, though the store
    /// may keep it before, as it does an older message that changed. The page before the oldest then holds it again.
    /// It moves to the page's place, so it shows once and in the store's order, and the next page reads on from
    /// before it. The copy shown stays, as the latest the model has.
    ///
    /// - Returns: The page, with the copies shown in place of those read.
    private func moveShownMessages(into page: [MessageRecord]) -> [MessageRecord] {
        let pageIDs = Set(page.map(\.key.id))
        var moved: [MessageRecord.ID: MessageRecord] = [:]
        messages.removeAll { message in
            guard pageIDs.contains(message.key.id) else { return false }
            moved[message.key.id] = message
            return true
        }
        guard !moved.isEmpty else { return page }
        log.debug("Moved \(moved.count) messages shown out of the store's order to their place in the page read")
        return page.map { moved[$0.key.id] ?? $0 }
    }

    // MARK: Read marks

    /// Marks the conversation read up to and including the message with `key`, as the person has seen it, and sends
    /// read receipts as the service's policy allows.
    ///
    /// Call it as messages come into view while the app is active. Nothing is sent when nothing from others is
    /// unread up to there; a mark asked for while one is on its way is sent after it, for the latest message asked.
    /// A failure is logged, not shown: the next mark covers the same messages.
    public func markRead(through key: MessageRecord.Key) async {
        guard phase == .ready else {
            log.debug("Not open: nothing marked read")
            return
        }
        guard hasUnread(through: key) else {
            log.debug("Nothing unread through \(redacted: key): no read mark")
            return
        }
        guard !isMarkingRead else {
            if nextReadTarget.map({ isLater(key, than: $0) }) ?? true {
                nextReadTarget = key
            }
            log.debug("A read mark is on its way: the next goes through \(redacted: key)")
            return
        }
        let session = session
        isMarkingRead = true
        var target: MessageRecord.Key? = key
        while let through = target, session == self.session {
            target = nil
            do {
                let read = try await service.markRead(through: through)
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
        await markRead(through: newest.key)
    }

    /// Whether a message from someone else is unread, shown up to and including the message with `key`.
    private func hasUnread(through key: MessageRecord.Key) -> Bool {
        guard let index = messages.firstIndex(where: { $0.key == key }) else { return false }
        return messages[...index].contains { $0.direction == .incoming && !$0.isRead && !$0.isDeleted }
    }

    /// Whether the message with `key` comes after the one with `other` among those shown.
    private func isLater(_ key: MessageRecord.Key, than other: MessageRecord.Key) -> Bool {
        guard let index = messages.firstIndex(where: { $0.key == key }) else { return false }
        guard let otherIndex = messages.firstIndex(where: { $0.key == other }) else { return true }
        return index > otherIndex
    }
}
