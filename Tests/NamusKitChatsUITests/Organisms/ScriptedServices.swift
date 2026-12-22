import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitGroups
import NamusKitMessaging
import NamusKitSearch
import Synchronization
@testable import NamusKitChatsUI

/// A failure a test makes a scripted service throw.
struct ScriptedFailure: Error, Equatable {}

/// An inbox's service over a real message store that fails, or holds a call, on command, and counts the calls made to
/// it.
final class ScriptedInboxService: InboxService {
    /// What the service does.
    enum Operation: Hashable, Sendable, CaseIterable {
        case loadSummaries, summaryUpdates, loadConversation, save, loadMessages, loadQuoted, markRead
        case removeConversation
    }

    private struct State {
        var failing: Set<Operation> = []
        var callCounts: [Operation: Int] = [:]
    }

    private let base: MessagingInboxService
    private let state = Mutex(State())
    /// Holds a call to ``Operation/loadSummaries`` while it's armed.
    let summariesGate = Gate()

    init(store: MessageStore, messenger: Messenger? = nil) {
        base = MessagingInboxService(store: store, messenger: messenger)
    }

    /// Makes every later call to `operations` throw ``ScriptedFailure``.
    func fail(_ operations: Set<Operation>) {
        state.withLock { $0.failing.formUnion(operations) }
    }

    /// Makes every operation work again.
    func stopFailing() {
        state.withLock { $0.failing.removeAll() }
    }

    /// How many times `operation` was called.
    func callCount(of operation: Operation) -> Int {
        state.withLock { $0.callCounts[operation, default: 0] }
    }

    private func check(_ operation: Operation) throws {
        let fails = state.withLock { state in
            state.callCounts[operation, default: 0] += 1
            return state.failing.contains(operation)
        }
        if fails {
            throw ScriptedFailure()
        }
    }

    func loadSummaries() async throws -> [ConversationSummary] {
        try check(.loadSummaries)
        await summariesGate.pass()
        return try await base.loadSummaries()
    }

    func summaryUpdates() async -> AsyncStream<[ConversationSummary]> {
        _ = try? check(.summaryUpdates)
        return await base.summaryUpdates()
    }

    func loadConversation(_ id: Conversation.ID) async throws -> Conversation? {
        try check(.loadConversation)
        return try await base.loadConversation(id)
    }

    func save(_ conversation: Conversation) async throws {
        try check(.save)
        try await base.save(conversation)
    }

    func loadMessages(in conversationID: Conversation.ID, limit: Int) async throws -> [Message] {
        try check(.loadMessages)
        return try await base.loadMessages(in: conversationID, limit: limit)
    }

    func loadMessages(_ ids: Set<Message.ID>) async throws -> [Message] {
        try check(.loadQuoted)
        return try await base.loadMessages(ids)
    }

    func markRead(in conversationID: Conversation.ID, through message: Message.ID) async throws -> [Message] {
        try check(.markRead)
        return try await base.markRead(in: conversationID, through: message)
    }

    func removeConversation(_ id: Conversation.ID) async throws {
        try check(.removeConversation)
        try await base.removeConversation(id)
    }
}

/// A search over a real index that fails, or holds a search until the test lets it go, on command.
final class ScriptedMessageSearch: MessageSearch {
    /// What the next searches do.
    enum Script: Sendable {
        /// Search the index.
        case search
        /// Throw the index's error.
        case fail(SearchError)
        /// Wait until the task that asked is cancelled, then throw ``SearchError/cancelled``, as an index does.
        case stopWhenCancelled
        /// Wait until ``Gate/open()``, cancelled or not, then find nothing: a search that finishes after what was
        /// typed next overtook it.
        case holdUntilOpened
    }

    private let base: IndexMessageSearch
    private let script: Mutex<Script>
    /// Holds the next search while the script says so.
    let gate = Gate()

    init(index: SearchIndex, script: Script = .search) {
        base = IndexMessageSearch(index: index)
        self.script = Mutex(script)
    }

    /// Changes what the next searches do, and arms the gate for the next one when the script holds it.
    func setScript(_ script: Script) {
        self.script.withLock { $0 = script }
        switch script {
        case .stopWhenCancelled, .holdUntilOpened: gate.arm()
        case .search, .fail: break
        }
    }

    func results(for query: SearchQuery, limit: Int) async throws(SearchError) -> [SearchResult] {
        switch script.withLock({ $0 }) {
        case .search:
            return try await base.results(for: query, limit: limit)
        case .fail(let error):
            throw error
        case .stopWhenCancelled:
            await withTaskCancellationHandler {
                await gate.pass()
            } onCancel: {
                gate.open()
            }
            throw .cancelled
        case .holdUntilOpened:
            await gate.pass()
            return []
        }
    }
}

/// The history an indexer reads, over a real message store, that holds a page it has read before handing it over, and
/// fails a page read, on command.
final class ScriptedMessageHistory: MessageHistory {
    private let store: MessageStore
    private let failsPages = Mutex(false)
    /// Holds the next page read, once it's armed, after it's read and before it's handed over.
    let pageGate = Gate()

    init(store: MessageStore) {
        self.store = store
    }

    /// Makes every later page read throw ``ScriptedFailure``, after the gate, as a read that failed would.
    func failPages() {
        failsPages.withLock { $0 = true }
    }

    func loadSummaries(includingArchived: Bool) async throws -> [ConversationSummary] {
        try await store.loadSummaries(includingArchived: includingArchived)
    }

    func loadMessages(in conversationID: Conversation.ID, before message: Message.ID?, limit: Int) async throws
        -> [Message] {
        let page = try await store.loadMessages(in: conversationID, before: message, limit: limit)
        await pageGate.pass()
        if failsPages.withLock({ $0 }) {
            throw ScriptedFailure()
        }
        return page
    }

    func updates() async -> AsyncStream<MessageStore.Change> {
        await store.updates()
    }
}

/// Holds the next caller of ``pass()`` once it's armed, until ``open()``, and lets a test wait for that caller to
/// arrive.
final class Gate: Sendable {
    private struct State {
        var isArmed = false
        var held: CheckedContinuation<Void, Never>?
        var hasArrived = false
        var arrivalWaiter: CheckedContinuation<Void, Never>?
        var isOpened = false
    }

    private let state = Mutex(State())

    /// Makes the next ``pass()`` wait for ``open()``.
    func arm() {
        state.withLock { state in
            state.isArmed = true
            state.isOpened = false
            state.hasArrived = false
        }
    }

    /// Goes through, or waits for ``open()`` while armed.
    func pass() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let (resumeNow, arrival) = state.withLock { state -> (Bool, CheckedContinuation<Void, Never>?) in
                guard state.isArmed, !state.isOpened else { return (true, nil) }
                state.isArmed = false
                state.held = continuation
                state.hasArrived = true
                defer { state.arrivalWaiter = nil }
                return (false, state.arrivalWaiter)
            }
            arrival?.resume()
            if resumeNow {
                continuation.resume()
            }
        }
    }

    /// Waits until a caller is held.
    func waitForArrival() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let hasArrived = state.withLock { state in
                if !state.hasArrived {
                    state.arrivalWaiter = continuation
                }
                return state.hasArrived
            }
            if hasArrived {
                continuation.resume()
            }
        }
    }

    /// Lets the held caller go, or the next one through.
    func open() {
        let held = state.withLock { state in
            state.isOpened = true
            state.isArmed = false
            defer { state.held = nil }
            return state.held
        }
        held?.resume()
    }
}

extension World {
    /// An inbox on a scripted service over the world's message store, and the world's contacts and groups unless
    /// others are given.
    func inbox(
        service: ScriptedInboxService,
        search: ScriptedMessageSearch? = nil,
        contacts: ContactStore? = nil,
        groups: GroupStore? = nil,
        files: (any FileStore)? = nil,
        policy: InboxPolicy = InboxPolicy()
    ) -> InboxModel {
        InboxModel(
            service: service,
            contacts: contacts ?? self.contacts,
            groups: groups ?? self.groups,
            search: search,
            files: files ?? self.files,
            policy: policy,
            clock: clock,
            making: InboxContent.Making(
                preview: MessagePreview.init,
                image: { _ in nil },
                groupID: { id in
                    guard case .group(let key) = id else { return nil }
                    return try? GroupID(hexEncoded: key)
                }
            ),
            log: log
        )
    }
}

/// What the inbox's preferences file holds, for tests that don't see the kit's internals.
enum PreferenceFile {
    /// The pins the file at `path` holds, the latest pinned first; nil when there's no file.
    static func pins(in files: any FileStore, at path: String = "inbox") throws -> [Conversation.ID]? {
        try files.load(path).map { try InboxPreferences.decoded(from: $0).pins }
    }
}
