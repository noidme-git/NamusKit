import Foundation
import NamusKitCore

extension ConversationModel {
    // MARK: Quotes beyond those shown

    /// The messages `messages` reply to that the model neither shows, holds, looks up now, nor looked up before.
    func quotedIDs(in messages: some Sequence<MessageRecord>) -> Set<MessageRecord.ID> {
        var wanted: Set<MessageRecord.ID> = []
        for message in messages where !message.isDeleted {
            guard let id = message.inReplyTo,
                  quotedMessages[id] == nil,
                  !pendingQuotes.contains(id),
                  !missingQuotes.contains(id),
                  !failedQuoteLookups.contains(id),
                  shownMessage(withID: id) == nil
            else { continue }
            wanted.insert(id)
        }
        return wanted
    }

    /// Whether older history is being read now, as a page or as the messages replies quote: changes to messages
    /// beyond those shown are held for what the read brings while it is.
    var isReadingHistory: Bool {
        isLoadingOlderMessages || !pendingQuotes.isEmpty
    }

    /// Looks up the messages with `ids` that replies quote, as part of a read the caller waits for and then shows.
    ///
    /// - Returns: Whether `session` is still the model's, so the caller goes on.
    func lookUpQuotes(_ ids: Set<MessageRecord.ID>, in session: Int) async -> Bool {
        guard !ids.isEmpty else { return session == self.session }
        beginQuoteLookup(ids)
        let result = await Self.fetchQuotes(ids, in: conversationID, from: service)
        guard session == self.session else { return false }
        endQuoteLookup(ids, with: result)
        return true
    }

    /// Looks up the messages with `ids` that new replies quote in a task of the model's own, and shows them once
    /// they're found. Call it once the timeline shows the replies: their quotes show as pending until then, since
    /// ``beginQuoteLookup(_:)`` came before.
    func lookUpQuotesInBackground(_ ids: Set<MessageRecord.ID>) {
        guard !ids.isEmpty else { return }
        quoteLookupCount += 1
        let job = Job.quoteLookup(quoteLookupCount)
        let session = session
        let service = service
        let conversationID = conversationID
        // The model isn't held while the service answers, so letting it go ends the lookup.
        tasks.run(job, Task { [weak self] in
            let result = await Self.fetchQuotes(ids, in: conversationID, from: service)
            guard let self else { return }
            self.tasks.finish(job)
            guard session == self.session else { return }
            self.endQuoteLookup(ids, with: result)
            self.rebuildTimeline()
        })
    }

    /// Marks the messages with `ids` as being looked up, so replies to them show no quote, rather than an unavailable
    /// one, until the lookup ends. Call it before the timeline shows the replies.
    func beginQuoteLookup(_ ids: Set<MessageRecord.ID>) {
        pendingQuotes.formUnion(ids)
    }

    /// The messages of the conversation with `ids` in the service, or why they couldn't be read.
    private static func fetchQuotes(
        _ ids: Set<MessageRecord.ID>,
        in conversationID: ConversationRecord.ID,
        from service: any ConversationService
    ) async -> Result<[MessageRecord], any Error> {
        do {
            return .success(try await service.loadMessages(Array(ids), in: conversationID))
        } catch {
            return .failure(error)
        }
    }

    /// Ends the lookup of the messages with `ids`: keeps those found in this conversation, the first in history for
    /// each identifier, at their latest when they changed while they were looked up, and marks the rest missing, or
    /// failed when the lookup failed. The caller shows the timeline again.
    private func endQuoteLookup(_ ids: Set<MessageRecord.ID>, with result: Result<[MessageRecord], any Error>) {
        pendingQuotes.subtract(ids)
        switch result {
        case .success(let found):
            for message in found where ids.contains(message.key.id) && message.key.conversationID == conversationID {
                if let kept = quotedMessages[message.key.id], kept.comesBefore(message) { continue }
                quotedMessages[message.key.id] = message
            }
            let changed = layHeldChanges(overQuotes: ids)
            let missing = ids.filter { quotedMessages[$0] == nil && shownMessage(withID: $0) == nil }
            missingQuotes.formUnion(missing)
            log.debug("""
                Looked up \(ids.count) quoted messages: \(ids.count - missing.count) found, \(changed) changed or \
                removed while looked up
                """)
        case .failure(let error):
            failedQuoteLookups.formUnion(ids)
            log.warning("Couldn't look up \(ids.count) quoted messages: their quotes show as unavailable: \(error)")
        }
        releaseHeldChangesOnceRead()
    }

    /// Lays what changed while the messages with `ids` were looked up over the copies found: a removed one goes, one
    /// saved since shows at its latest, and one that arrived since shows as it came when it's the first in history.
    ///
    /// - Returns: How many of them changed.
    private func layHeldChanges(overQuotes ids: Set<MessageRecord.ID>) -> Int {
        var changed = 0
        for id in ids {
            var quoted = quotedMessages[id]
            if let found = quoted {
                quoted = heldChanges.isRemoved(found.key) ? nil : heldChanges.latest(found.key) ?? found
            }
            if let arrived = heldChanges.first(withID: id), quoted.map({ arrived.comesBefore($0) }) ?? true {
                quoted = arrived
            }
            guard quoted != quotedMessages[id] else { continue }
            quotedMessages[id] = quoted
            changed += 1
        }
        return changed
    }

    /// Forgets the changes held while history was read, once no read is under way.
    func releaseHeldChangesOnceRead() {
        guard !isReadingHistory, heldChanges.count > 0 else { return }
        heldChanges = HeldChanges()
    }
}
