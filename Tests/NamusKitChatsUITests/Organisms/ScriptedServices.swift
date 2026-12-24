import Foundation
import NamusKitChatUI
import NamusKitCore
import NamusKitSearch
import Synchronization
@testable import NamusKitChatsUI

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

    func messages(
        matching query: SearchQuery,
        in conversations: Set<ConversationRecord.ID>?,
        limit: Int
    ) async throws -> [MessageSearchResult] {
        switch script.withLock({ $0 }) {
        case .search:
            return try await base.messages(matching: query, in: conversations, limit: limit)
        case .fail(let error):
            throw error
        case .stopWhenCancelled:
            await withTaskCancellationHandler {
                await gate.pass()
            } onCancel: {
                gate.open()
            }
            throw SearchError.cancelled
        case .holdUntilOpened:
            await gate.pass()
            return []
        }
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

/// What the inbox's preferences file holds, for tests that don't see the kit's internals.
enum PreferenceFile {
    /// The pins the file at `path` holds, the latest pinned first; nil when there's no file.
    static func pins(in files: any FileStore, at path: String = "inbox") throws -> [ConversationRecord.ID]? {
        try files.load(path).map { try InboxPreferences.decoded(from: $0).pins }
    }
}
