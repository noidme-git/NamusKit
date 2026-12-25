import Foundation
import NamusKitCore
import Synchronization

/// Merges one subscription's updates from several relays: each event once, and the end of stored events once, when
/// every relay it waits for has sent it or closed the subscription.
final class SubscriptionMerge: Sendable {
    private struct State {
        var seen: RecentEventIDs
        /// The relays that sent the end of their stored events or closed the subscription.
        var answered: Set<URL> = []
        /// The relays that closed the subscription, or whose updates ended, as they do when the relay leaves the pool.
        var closed: Set<URL> = []
        var hasReachedEnd = false
        /// How many updates the full queue has dropped since the reader last kept up.
        var droppedUpdates = 0
    }

    /// The reason the reader is given for a relay whose updates end before it closes the subscription, as they do
    /// when it leaves the pool: no code, as the relay itself said nothing.
    static let leftThePool = RelayReason("the relay left the pool")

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

    /// Forwards the sources' updates until every source has ended, or the task is cancelled.
    ///
    /// The end of stored events comes once every relay the merge was made awaiting has sent the end of its stored
    /// events or closed the subscription, or when `storedEventsTimeout` passes first, on `stopwatch`. A source whose
    /// relay the merge doesn't await delivers its events, and is never waited for. A source that ends before its relay
    /// closed the subscription, as it does when the pool ends it for a relay that left, has closed it: the reader is
    /// told, with ``leftThePool``, and the end of stored events no longer waits for it. One that ends because the task
    /// is cancelled tells nothing.
    ///
    /// - Parameter storedEventsTimeout: How long the end of stored events waits for the relays the merge awaits; nil
    ///   to wait however long, so it comes only once each of them has sent it or closed the subscription.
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
                    if !Task.isCancelled {
                        self.closeIfOpen(url)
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
                state.closed.insert(url)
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

    /// Takes the end of the updates of the relay at `url`: unless the relay closed the subscription, it has now, for
    /// the reader and for the end of stored events.
    private func closeIfOpen(_ url: URL) {
        let output: [SubscriptionUpdate] = state.withLock { state in
            guard state.closed.insert(url).inserted else { return [] }
            state.answered.insert(url)
            return [.closed(Self.leftThePool, relay: url)] + Self.endIfAnswered(&state, awaited: awaited)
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
