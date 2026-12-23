import Foundation
import NamusKitChatUI
import NamusKitCore
import NamusKitNotifications

extension InboxModel {
    // MARK: Muting a conversation

    /// Mutes a conversation for `length`, replacing any mute it had: until the person unmutes it by default. Its new
    /// messages don't alert them, its unread count shows in quiet colours and leaves ``badgeCount``, and its row
    /// offers Unmute until the mute ends. A length of no time, or less, unmutes it.
    ///
    /// Offer the person `MuteLength.standardChoices`, 8 hours, 1 week and always, or the app's own lengths. The
    /// conversation is muted through the service, where notifications and other screens see it.
    ///
    /// - Throws: ``InboxError/conversationNotFound`` when the inbox has no such conversation, and
    ///   ``InboxError/storageFailed`` when the service couldn't mute it.
    public func mute(_ id: ConversationRecord.ID, for length: MuteLength = .always) async throws(InboxError) {
        var end: Date?
        try await updateConversation(id, doing: "mute") { end = try await $0.mute(id, for: length) } patch: {
            $0.muteEnd = end
        }
        log.info("Muted \(redacted: id) \(public: Self.lasting(length))")
    }

    /// Unmutes a conversation, so it alerts the person again. Its own mute comes off, and so does its person's while
    /// they're muted, which lets every conversation with them alert again.
    ///
    /// - Throws: ``InboxError/conversationNotFound`` when the inbox has no such conversation, and
    ///   ``InboxError/storageFailed`` when the service couldn't unmute it.
    public func unmute(_ id: ConversationRecord.ID) async throws(InboxError) {
        let summary = try requireSummary(id, doing: "unmute")
        try await updateConversation(id, doing: "unmute") { try await $0.unmute(id) } patch: {
            $0.muteEnd = nil
        }
        log.info("Unmuted \(redacted: id)")
        guard let person = summary.conversation.person, let end = summary.personMuteEnd, end > now() else { return }
        log.debug("\(redacted: id) is muted by its person's mute too: unmuting them")
        try await unmute(person)
    }

    // MARK: Muting a person

    /// Mutes a person for `length`, replacing any mute they had: until the person using the app unmutes them by
    /// default. It covers every conversation with them, those about a subject included, as a conversation's own mute
    /// does, but never a group's. A length of no time, or less, unmutes them.
    ///
    /// - Throws: ``InboxError/storageFailed`` when the service couldn't mute them.
    public func mute(_ person: PersonID, for length: MuteLength = .always) async throws(InboxError) {
        let end: Date?
        do {
            end = try await service.mute(person, for: length)
        } catch {
            log.error("Couldn't mute person \(redacted: person): \(error)")
            throw .storageFailed
        }
        patchConversations(with: person) { $0.personMuteEnd = end }
        await settle()
        log.info("Muted person \(redacted: person) \(public: Self.lasting(length))")
    }

    /// Unmutes a person: their conversations alert again, but for those muted on their own.
    ///
    /// - Throws: ``InboxError/storageFailed`` when the service couldn't unmute them.
    public func unmute(_ person: PersonID) async throws(InboxError) {
        do {
            try await service.unmute(person)
        } catch {
            log.error("Couldn't unmute person \(redacted: person): \(error)")
            throw .storageFailed
        }
        patchConversations(with: person) { $0.personMuteEnd = nil }
        await settle()
        log.info("Unmuted person \(redacted: person)")
    }

    // MARK: When a mute ends

    /// Waits for the soonest end of a timed mute, while the model runs, to show its conversation unmuted then; a wait
    /// for an end that's no longer the soonest stops.
    func waitForMuteEnd() {
        let next = isStarted ? content.nextMuteEnd() : nil
        guard next != muteEndWait?.end else { return }
        muteEndWait?.task.cancel()
        muteEndWait = nil
        guard let next else { return }
        let delay = Duration.seconds(next.timeIntervalSince(content.date))
        // Measured from now, so a task that starts late still ends the wait when the mute ends.
        let deadline = stopwatch.elapsed + delay
        let run = runID
        let task = Task { [weak self, stopwatch] in
            do {
                try await stopwatch.sleep(until: deadline)
            } catch {
                return
            }
            self?.muteEnded(at: next, run: run)
        }
        muteEndWait = (next, task)
        log.debug("Waiting \(delay) for a mute to end")
    }

    /// Shows the rows again once the mute that ends at `end` has, unless the model stopped or waits for another.
    private func muteEnded(at end: Date, run: Int) {
        guard run == runID, muteEndWait?.end == end else { return }
        muteEndWait = nil
        log.debug("A mute ended: showing its conversation unmuted")
        rebuild()
    }

    // MARK: Helpers

    /// Patches the summary of every conversation with `person` alone, as after a mute on them that the service will
    /// confirm. The caller makes the rows again.
    private func patchConversations(with person: PersonID, _ change: (inout ConversationRecord.Summary) -> Void) {
        for index in content.summaries.indices
        where content.summaries[index].conversation.kind == .direct
            && content.summaries[index].conversation.person == person {
            change(&content.summaries[index])
        }
    }

    /// How long a mute of `length` lasts, as the log says it.
    private static func lasting(_ length: MuteLength) -> String {
        switch length.duration {
        case nil: "until unmuted"
        case let duration? where duration > .zero: "for \(duration)"
        case .some: "for no time: unmuted"
        }
    }
}
