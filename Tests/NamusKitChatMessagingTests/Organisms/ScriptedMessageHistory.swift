import NamusKitMessaging
import Synchronization
@testable import NamusKitChatMessaging

/// A failure a stand-in throws on command.
struct ScriptedFailure: Error, Equatable {}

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

    /// Makes every later page read throw ``ScriptedFailure``, after the gate, as a read that failed would; or, given
    /// false, read again as the store does.
    func failPages(_ fails: Bool = true) {
        failsPages.withLock { $0 = fails }
    }

    func loadSummaries(includingArchived: Bool) async throws -> [ConversationSummary] {
        try await store.loadSummaries(includingArchived: includingArchived)
    }

    func loadMessages(in conversationID: Conversation.ID, before message: Message.Key?, limit: Int) async throws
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
