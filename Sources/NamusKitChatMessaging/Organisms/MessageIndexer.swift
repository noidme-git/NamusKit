import Foundation
import NamusKitChatUI
import NamusKitChatsUI
import NamusKitCore
import NamusKitMessaging
import NamusKitSearch

/// Keeps a search index in step with a NamusKitMessaging store, so an inbox finds messages by their words through
/// NamusKitChatsUI's `IndexMessageSearch`.
///
/// Each message is one document in the index, as NamusKitChatsUI's `MessageDocument` makes it from the message's
/// record: saved as it arrives or is edited, and taken out when it's deleted for everyone, removed from the device, or
/// its conversation is. A document's identifier holds the message's whole key, so two people who use one message
/// identifier in a conversation each keep theirs. ``start()`` follows the store's changes from then on; ``rebuild()``
/// indexes everything the store holds, for the first run, or after the index was lost or missed changes. The two run
/// side by side: a change that comes while a rebuild saves a page it read before the change is brought in after that
/// page, so a rebuild never brings back the words of a message deleted or edited meanwhile.
///
/// ```swift
/// let indexer = MessageIndexer(store: messageStore, index: searchIndex, log: log)
/// try await indexer.start()
/// if isFirstRun {
///     try await indexer.rebuild()
/// }
/// ```
///
/// An index written by an earlier version holds documents of kind "message", which name a message by its identifier
/// alone: ``start()`` finds them, rebuilds the index, and then takes them out, so a rebuild cut short is done again at
/// the next start.
///
/// Give the indexer an index of the app's own, or one whose other documents aren't of kind "message" or "message.2".
/// It logs under "chat-messaging.indexer", conversations only redacted, and never a message's words.
public actor MessageIndexer {
    /// How many messages a rebuild reads and saves at a time.
    static let pageSize = 200
    /// The kind of the documents an earlier version wrote, which name a message by its identifier alone.
    static let earlierKind: SearchDocument.Kind = "message"

    private let history: any MessageHistory
    private let index: SearchIndex
    private let log: Log
    /// Whether ``start()`` was called and ``stop()`` wasn't since: set before the start waits for the store, so a
    /// second start meanwhile does nothing.
    private var isFollowing = false
    /// Counts starts and stops, so a start that resumes after a stop, or after a stop and another start, drops its
    /// stream.
    private var runID = 0
    private var followTask: Task<Void, Never>?
    /// How many pages a rebuild has read and not yet saved, counting the one whose held changes are being brought in:
    /// while any is open, changes are held, since such a page may be a copy from before them.
    private var openPages = 0
    /// The changes that came while a page was open, in the order they came, to bring in once it's saved.
    private var heldChanges: [MessageStore.Change] = []

    /// Creates an indexer. It changes nothing until ``start()`` or ``rebuild()``.
    ///
    /// - Parameters:
    ///   - store: The messages to index.
    ///   - index: The index to keep them in.
    ///   - log: Where the indexer writes what it indexes and what fails; nothing by default.
    public init(store: MessageStore, index: SearchIndex, log: Log = .disabled) {
        self.init(history: store, index: index, log: log)
    }

    /// Creates an indexer that reads `history`: a store, or a stand-in in tests.
    init(history: any MessageHistory, index: SearchIndex, log: Log = .disabled) {
        self.history = history
        self.index = index
        var log = log
        log.category = "chat-messaging.indexer"
        self.log = log
    }

    deinit {
        followTask?.cancel()
    }

    /// Follows the store's changes, and keeps the index in step with them, until ``stop()`` or until the indexer goes.
    /// Every change made after it returns reaches the index. Calling it again while it follows, or while it's
    /// starting, does nothing.
    ///
    /// When the index holds documents an earlier version wrote, it rebuilds the index and then takes them out, before
    /// it returns: once, unless the rebuild fails, when the next start tries again.
    ///
    /// - Throws: The index's error when it can't be read or written, and what ``rebuild()`` throws; the indexer
    ///   follows the store all the same.
    public func start() async throws {
        guard !isFollowing else {
            log.debug("Following the store already: the start does nothing")
            return
        }
        isFollowing = true
        runID &+= 1
        let run = runID
        let changes = await history.updates()
        guard runID == run else {
            log.debug("Stopped while starting: the stream of changes is dropped")
            return
        }
        followTask = Task { [weak self] in
            for await change in changes {
                guard let self else { return }
                await self.apply(change)
            }
        }
        log.info("Started indexing messages as they change")
        try await rebuildEarlierDocuments()
    }

    /// Stops following the store once the change it's bringing in, if any, is in: no change made after it returns
    /// reaches the index. What's indexed stays.
    public func stop() async {
        guard isFollowing else {
            log.debug("Not following the store: the stop does nothing")
            return
        }
        isFollowing = false
        runID &+= 1
        let task = followTask
        followTask = nil
        task?.cancel()
        log.info("Stopped indexing messages")
        await task?.value
    }

    /// Indexes every message the store holds, in place of every message's document the index holds.
    ///
    /// Each message with words or named files is a document, in the container of its conversation's identifier, with
    /// its words as the body and its files' names as keywords.
    ///
    /// - Throws: The store's error when it can't be read, the index's when it can't be written, and
    ///   `CancellationError` when the task is cancelled; what's indexed by then stays.
    public func rebuild() async throws {
        var messageCount = 0
        var conversationCount = 0
        do {
            try await index.removeAll(matching: MessageDocument.filter())
            for summary in try await history.loadSummaries(includingArchived: true) {
                messageCount += try await indexMessages(in: summary.id)
                conversationCount += 1
            }
        } catch {
            log.error("Couldn't rebuild the index after \(messageCount) messages: \(error)")
            throw error
        }
        log.info("Rebuilt the index: \(messageCount) messages in \(conversationCount) conversations")
    }

    /// Rebuilds the index when it holds documents an earlier version wrote, then takes them out. They go only once the
    /// rebuild is done, since no search reads them: a rebuild that fails or is cancelled leaves them, so the next
    /// start rebuilds again.
    private func rebuildEarlierDocuments() async throws {
        let earlier = SearchFilter.kind(Self.earlierKind)
        let count: Int
        do {
            count = try await index.count(matching: earlier)
        } catch {
            log.error("Couldn't count the documents of an earlier version: \(error)")
            throw error
        }
        guard count > 0 else { return }
        log.notice("Found documents of an earlier version: rebuilding the index in their place")
        try await rebuild()
        do {
            try await index.removeAll(matching: earlier)
        } catch {
            log.error("Couldn't take out the documents of an earlier version: \(error)")
            throw error
        }
    }

    /// Indexes the messages of one conversation, a page at a time, newest first.
    ///
    /// - Returns: How many documents it saved.
    private func indexMessages(in conversation: Conversation.ID) async throws -> Int {
        var count = 0
        var before: Message.Key?
        while true {
            try Task.checkCancellation()
            let (page, saved) = try await indexPage(of: conversation, before: before)
            count += saved
            guard page.count == Self.pageSize, let oldest = page.first else { break }
            before = oldest.key
        }
        log.debug("Indexed \(count) messages of \(redacted: conversation)")
        return count
    }

    /// Reads one page of a conversation and saves its documents, holding the changes that come in between and
    /// bringing them in once it's saved, or has failed: the page, read before them, can't undo them.
    ///
    /// - Returns: The messages read, oldest first, and how many documents it saved.
    private func indexPage(
        of conversation: Conversation.ID,
        before: Message.Key?
    ) async throws -> (page: [Message], saved: Int) {
        openPages += 1
        let outcome: Result<(page: [Message], saved: Int), any Error>
        do {
            let page = try await history.loadMessages(in: conversation, before: before, limit: Self.pageSize)
            let documents = page.compactMap(Self.document(for:))
            if !documents.isEmpty {
                try await index.save(documents)
            }
            outcome = .success((page, documents.count))
        } catch {
            outcome = .failure(error)
        }
        await closePage()
        return try outcome.get()
    }

    /// Closes a page: the last one open brings in the changes held, in the order they came, holding those that come
    /// meanwhile too, until none is left.
    private func closePage() async {
        var count = 0
        // Another page opened meanwhile may be a copy from before what's left: the last to close brings that in.
        while openPages == 1, !heldChanges.isEmpty {
            await write(heldChanges.removeFirst())
            count += 1
        }
        openPages -= 1
        if count > 0 {
            log.debug("Brought in \(count) changes held while a rebuild saved a page read before them")
        }
    }

    /// Brings one change of the store to the index, or holds it while a rebuild has a page open.
    func apply(_ change: MessageStore.Change) async {
        guard openPages == 0 else {
            heldChanges.append(change)
            log.debug("Held a change while a rebuild saves a page read before it")
            return
        }
        await write(change)
    }

    /// Writes one change of the store to the index.
    private func write(_ change: MessageStore.Change) async {
        do throws(SearchError) {
            switch change {
            case .conversationSaved:
                return
            case .messagesSaved(let messages, let conversation):
                var documents: [SearchDocument] = []
                var emptied: [String] = []
                for message in messages {
                    if let document = Self.document(for: message) {
                        documents.append(document)
                    } else {
                        emptied.append(MessageDocument.id(of: MessageRecord.Key(message.key)))
                    }
                }
                if !documents.isEmpty {
                    try await index.save(documents)
                }
                if !emptied.isEmpty {
                    try await index.remove(emptied)
                }
                log.debug("""
                    Indexed \(documents.count) messages of \(redacted: conversation), and took out \(emptied.count) \
                    with nothing to find
                    """)
            case .messagesRemoved(let keys, let conversation):
                try await index.remove(keys.map { MessageDocument.id(of: MessageRecord.Key($0)) })
                log.debug("Took \(keys.count) removed messages of \(redacted: conversation) out of the index")
            case .conversationRemoved(let conversation):
                try await index.removeAll(matching: MessageDocument.filter(in: [ConversationRecord.ID(conversation)]))
                log.debug("Took the messages of removed conversation \(redacted: conversation) out of the index")
            case .allRemoved:
                try await index.removeAll(matching: MessageDocument.filter())
                log.info("Took every message out of the index, as the store removed everything")
            }
        } catch {
            log.error("Couldn't bring a change to the index, a rebuild brings it: \(error)")
        }
    }

    /// The document of `message`, or nil when there's nothing in it to find. What a document holds is the message's
    /// words and its files' names, whatever part it carries, so the offer kind doesn't matter here.
    private static func document(for message: Message) -> SearchDocument? {
        MessageDocument.document(for: MessageRecord(message, offerKind: Message.Offer.defaultKind))
    }
}
