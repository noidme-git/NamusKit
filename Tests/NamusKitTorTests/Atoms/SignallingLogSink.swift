import NamusKitCore
import Synchronization

/// A log sink a test can wait on: it keeps every entry, and wakes the tasks waiting for an entry that says something.
///
/// It tells a test that the code under test has reached a point it logs, such as a call that has started waiting,
/// without sleeping.
final class SignallingLogSink: LogSink {
    private struct State {
        var entries: [LogEntry] = []
        var waiters: [(text: String, continuation: CheckedContinuation<Void, Never>)] = []
    }

    private let state = Mutex(State())

    /// The entries recorded so far, in order.
    var entries: [LogEntry] {
        state.withLock { $0.entries }
    }

    func record(_ entry: LogEntry) {
        let ready = state.withLock { state in
            state.entries.append(entry)
            let ready = state.waiters.filter { entry.message.contains($0.text) }.map(\.continuation)
            state.waiters.removeAll { entry.message.contains($0.text) }
            return ready
        }
        ready.forEach { $0.resume() }
    }

    /// Returns once an entry whose message contains `text` has been recorded.
    func waitForEntry(containing text: String) async {
        await withCheckedContinuation { continuation in
            let isDone = state.withLock { state in
                guard !state.entries.contains(where: { $0.message.contains(text) }) else { return true }
                state.waiters.append((text, continuation))
                return false
            }
            if isDone {
                continuation.resume()
            }
        }
    }
}
