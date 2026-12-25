import Foundation
import NamusKitCore
import Synchronization

/// Merges one subscription's updates from several relays: each event once, and the end of stored events once, when
/// every relay it waits for has sent it or closed the subscription.
final class SubscriptionMerge: Sendable {
    private struct State {
        var seen: RecentEventIDs
        var answered: Set<URL> = []
        var hasReachedEnd = false
        /// How many updates the full queue has dropped since the reader last kept up.
        var droppedUpdates = 0
    }

    /// The relays whose end of stored events, or closing, the merge's end of stored events waits for.
    private let awaited: Set<URL>
    private let continuation: AsyncStream<SubscriptionUpdate>.Continuation
    private let log: Log
    private let state: Mutex<State>

    /// Creates a merge of relays' updates into `continuation`.
    ///
    /// - Parameters:
    ///   - awaited: The relays whose end of stored events, or closing, its end of stored events waits for; a relay it
    ///     merges that isn't here delivers its events, but is never waited for.
    ///   - capacity: How many event IDs it remembers, to deliver each event once.
    ///   - log: Where the merge logs, under the pool's category, "nostr.pool", the copies it drops, a late end of
    ///     stored events, and a reader that falls behind.
    init(
        awaiting awaited: Set<URL>,
        capacity: Int,
        continuation: AsyncStream<SubscriptionUpdate>.Continuation,
        log: Log = .disabled
    ) {
        self.awaited = awaited
        self.continuation = continuation
        var log = log
        log.category = "nostr.pool"
        self.log = log
        state = Mutex(State(seen: RecentEventIDs(capacity: capacity)))
    }

    /// Forwards the sources' updates until every source has ended, or the task is cancelled, and sends the end of
    /// stored events when `storedEventsTimeout` passes first, on `stopwatch`.
    ///
    /// - Parameter storedEventsTimeout: How long the end of stored events waits for every source; nil to wait however
    ///   long, so it comes only once each has sent it or closed the subscription.
    func run(
        _ sources: [(URL, Subscription)],
        storedEventsTimeout: Duration?,
        stopwatch: Stopwatch
    ) async {
        await withTaskGroup(of: Bool.self) { group in
            for (url, source) in sources {
                group.addTask {
                    for await update in source {
                        self.receive(update, from: url)
                    }
                    return true
                }
            }
            if let storedEventsTimeout {
                group.addTask {
                    do {
                        try await stopwatch.sleep(for: storedEventsTimeout)
                        if self.endStoredEvents() {
                            self.log.notice("""
                                Not every relay sent the end of stored events within \(storedEventsTimeout): sending \
                                it anyway
                                """)
                        }
                    } catch {}
                    return false
                }
            }
            var endedSources = 0
            while let sourceEnded = await group.next() {
                guard sourceEnded else { continue }
                endedSources += 1
                if endedSources == sources.count {
                    group.cancelAll()
                }
            }
        }
    }

    /// Takes an update from the relay at `url`.
    func receive(_ update: SubscriptionUpdate, from url: URL) {
        let output: [SubscriptionUpdate]? = state.withLock { state in
            switch update {
            case .event(let event, _):
                // nil for a copy, logged once the lock is let go.
                return state.seen.insert(event.id) ? [update] : nil
            case .endOfStoredEvents:
                state.answered.insert(url)
                return Self.endIfAnswered(&state, awaited: awaited)
            case .closed:
                state.answered.insert(url)
                return [update] + Self.endIfAnswered(&state, awaited: awaited)
            }
        }
        guard let output else {
            log.debug("Dropped a copy of an event another relay delivered")
            return
        }
        for update in output {
            yield(update)
        }
    }

    /// Sends the end of stored events, if it hasn't been sent, and returns whether it sent it.
    @discardableResult
    func endStoredEvents() -> Bool {
        let isFirst = state.withLock { state in
            defer { state.hasReachedEnd = true }
            return !state.hasReachedEnd
        }
        if isFirst {
            yield(.endOfStoredEvents)
        }
        return isFirst
    }

    /// Hands `update` to the reader, and logs when its full queue drops older updates to make room.
    private func yield(_ update: SubscriptionUpdate) {
        let result = continuation.yield(update)
        let report: (isFirst: Bool, lost: Int)? = state.withLock { state in
            switch result {
            case .dropped:
                state.droppedUpdates += 1
                return state.droppedUpdates == 1 ? (true, 0) : nil
            case .enqueued where state.droppedUpdates > 0:
                defer { state.droppedUpdates = 0 }
                return (false, state.droppedUpdates)
            default:
                return nil
            }
        }
        guard let report else { return }
        if report.isFirst {
            log.warning("A merged subscription's reader fell behind; dropping its oldest updates")
        } else {
            log.warning("A merged subscription's reader fell behind and lost \(report.lost) updates")
        }
    }

    private static func endIfAnswered(_ state: inout State, awaited: Set<URL>) -> [SubscriptionUpdate] {
        guard !state.hasReachedEnd, awaited.isSubset(of: state.answered) else { return [] }
        state.hasReachedEnd = true
        return [.endOfStoredEvents]
    }
}
