import Foundation
import NamusKitCore
import Synchronization

/// Several relays used together: it publishes to the ones you choose and collects each one's answer, and merges
/// subscriptions across them, delivering each event once.
///
/// Make each ``Relay`` with its own connector and credentials, and hand them to the pool. Each relay reconnects on
/// its own; the pool only spreads the work and merges the results.
///
/// ```swift
/// let pool = RelayPool(relays: urls.map { Relay(url: $0) })
/// await pool.start()
///
/// let outcomes = await pool.publish(event)
/// if !outcomes.values.contains(where: \.isAccepted) { keepForLater(event) }
///
/// for await update in try await pool.subscribe(to: [Filter(kinds: [.giftWrap], tags: ["p": [me]])]) {
///     if case .event(let wrap, _) = update { open(wrap) }
/// }
/// ```
public actor RelayPool {
    /// How a pool merges subscriptions.
    public struct Configuration: Sendable, Equatable {
        /// How long a merged subscription waits for every relay to send the end of its stored events before it
        /// sends ``SubscriptionUpdate/endOfStoredEvents`` anyway, so one slow or unreachable relay doesn't hold it up.
        public var storedEventsTimeout: Duration

        /// How many event IDs each merged subscription remembers to deliver each event once.
        public var deduplicationCapacity: Int

        /// How many updates each merged subscription keeps for a reader that hasn't taken them yet.
        ///
        /// As for a single relay's ``Relay/Configuration/updateQueueCapacity``: when the reader falls this far
        /// behind, the oldest updates it hasn't taken are dropped to make room, and the pool logs how many.
        public var updateQueueCapacity: Int

        /// Creates a configuration.
        ///
        /// - Parameters:
        ///   - storedEventsTimeout: How long to wait for every relay's end of stored events; 10 seconds by default.
        ///   - deduplicationCapacity: How many event IDs each merged subscription remembers; 10,000 by default.
        ///   - updateQueueCapacity: How many updates each merged subscription keeps for its reader; 1,000 by
        ///     default.
        public init(
            storedEventsTimeout: Duration = .seconds(10),
            deduplicationCapacity: Int = 10_000,
            updateQueueCapacity: Int = 1_000
        ) {
            self.storedEventsTimeout = storedEventsTimeout
            self.deduplicationCapacity = deduplicationCapacity
            self.updateQueueCapacity = updateQueueCapacity
        }
    }

    private let configuration: Configuration
    private let sleep: @Sendable (Duration) async throws -> Void
    private let log: Log
    private var members: [Relay]
    private var isStarted = false
    /// The tasks merging each open subscription, by ID, with the token of the subscribe call that started each.
    private var merges: [String: (token: UInt64, task: Task<Void, Never>)] = [:]
    private var lastToken: UInt64 = 0
    /// Whether a change to the members or the subscriptions is under way; the others wait their turn, in order.
    private var isChanging = false
    private var waitingChanges: [CheckedContinuation<Void, Never>] = []

    /// Creates a pool of relays, disconnected until ``start()`` is called.
    ///
    /// - Parameters:
    ///   - relays: The relays, one per URL: of several with the same URL, the last is kept.
    ///   - configuration: How the pool merges subscriptions.
    ///   - clock: The clock the pool's waits go through.
    ///   - log: Where the pool logs, under the category "nostr.pool", with URLs and IDs redacted. Silent by default.
    public init(
        relays: [Relay] = [],
        configuration: Configuration = Configuration(),
        clock: some Clock<Duration> = ContinuousClock(),
        log: Log = .disabled
    ) {
        var unique: [Relay] = []
        for relay in relays {
            unique.removeAll { $0.url == relay.url }
            unique.append(relay)
        }
        members = unique
        self.configuration = configuration
        sleep = { duration in try await clock.sleep(for: duration) }
        var log = log
        log.category = "nostr.pool"
        self.log = log
    }

    /// The pool's relays, in the order they were added.
    public var relays: [Relay] {
        members
    }

    /// The relay with `url`, if the pool has one.
    public func relay(for url: URL) -> Relay? {
        members.first { $0.url == url }
    }

    /// Starts every relay connecting, and the relays added later too.
    public func start() async {
        await beginChange()
        defer { endChange() }
        isStarted = true
        log.info("Starting \(members.count) relay(s)")
        for relay in members {
            await relay.start()
        }
    }

    /// Disconnects every relay.
    public func stop() async {
        await beginChange()
        defer { endChange() }
        isStarted = false
        log.info("Stopping \(members.count) relay(s)")
        for relay in members {
            await relay.stop()
        }
    }

    /// Adds a relay, replacing and stopping any with the same URL, and starts it if the pool is started.
    ///
    /// Subscriptions already open stay on the relays they were opened on.
    public func add(_ relay: Relay) async {
        await beginChange()
        defer { endChange() }
        let replaced = takeMember(relay.url)
        members.append(relay)
        log.notice("\(public: replaced == nil ? "Added" : "Replaced") the relay \(redacted: relay.url.absoluteString)")
        await replaced?.stop()
        if isStarted {
            await relay.start()
        }
    }

    /// Removes and stops the relay with `url`, if the pool has one.
    public func remove(_ url: URL) async {
        await beginChange()
        defer { endChange() }
        guard let removed = takeMember(url) else {
            log.debug("No relay \(redacted: url.absoluteString) to remove")
            return
        }
        log.notice("Removed the relay \(redacted: url.absoluteString)")
        await removed.stop()
    }

    /// Removes the relay with `url` from the members, and returns it.
    private func takeMember(_ url: URL) -> Relay? {
        guard let index = members.firstIndex(where: { $0.url == url }) else { return nil }
        return members.remove(at: index)
    }

    /// Waits until no other change to the members or the subscriptions is under way, then starts this one.
    ///
    /// Changes await the relays, which lets other calls into the pool run meanwhile; taking turns keeps two of them
    /// from interleaving, as two subscriptions with one ID, or two relays with one URL.
    private func beginChange() async {
        guard isChanging else {
            isChanging = true
            return
        }
        await withCheckedContinuation { waitingChanges.append($0) }
    }

    /// Ends a change, and lets the next waiting one start.
    private func endChange() {
        if waitingChanges.isEmpty {
            isChanging = false
        } else {
            waitingChanges.removeFirst().resume()
        }
    }

    /// Publishes `event` to the chosen relays at once, and returns each one's answer.
    ///
    /// Each relay's answer comes within its own ``Relay/Configuration/publishTimeout``, so a slow relay holds the
    /// result up no longer than that.
    ///
    /// - Parameters:
    ///   - event: The event to publish.
    ///   - urls: The relays to publish to; every relay of the pool by default. URLs the pool has no relay for are
    ///     left out of the result.
    /// - Returns: Each chosen relay's outcome, by URL.
    public func publish(_ event: Event, to urls: Set<URL>? = nil) async -> [URL: PublishOutcome] {
        let chosen = members.filter { urls?.contains($0.url) ?? true }
        let outcomes = await withTaskGroup(of: (URL, PublishOutcome).self) { group in
            for relay in chosen {
                group.addTask { (relay.url, await relay.publish(event)) }
            }
            var outcomes: [URL: PublishOutcome] = [:]
            for await (url, outcome) in group {
                outcomes[url] = outcome
            }
            return outcomes
        }
        let accepted = outcomes.values.filter(\.isAccepted).count
        let eventID = event.id.hexEncodedString()
        if outcomes.isEmpty {
            log.warning("Published \(redacted: eventID) to no relay: none was chosen")
        } else if accepted == 0 {
            log.error("Event \(redacted: eventID) accepted by none of \(outcomes.count) relay(s)")
        } else {
            log.info("Event \(redacted: eventID) accepted by \(accepted) of \(outcomes.count) relay(s)")
        }
        return outcomes
    }

    /// Subscribes on the chosen relays to the events that match any of `filters`, merged: each event comes once,
    /// whichever relays send it, and the end of stored events comes once, when every relay has sent it or closed the
    /// subscription, or after ``Configuration/storedEventsTimeout``.
    ///
    /// The subscription has the same ID on every relay. It ends when every relay has closed it, when it's no longer
    /// iterated, or with ``unsubscribe(_:)``.
    ///
    /// - Parameters:
    ///   - filters: Which events to deliver: those matching any of them.
    ///   - urls: The relays to subscribe on; every relay of the pool by default.
    ///   - id: The subscription's ID, at most 64 characters; a random one by default.
    /// - Throws: ``NostrError/invalidSubscriptionID`` for an empty or overlong ID.
    public func subscribe(
        to filters: [Filter],
        on urls: Set<URL>? = nil,
        id: String? = nil
    ) async throws(NostrError) -> Subscription {
        let id = id ?? SubscriptionID.random()
        do throws(NostrError) {
            try SubscriptionID.validate(id)
        } catch {
            log.warning("Refused a subscription whose ID is empty or too long")
            throw error
        }
        await beginChange()
        defer { endChange() }
        if let replaced = merges.removeValue(forKey: id) {
            log.debug("Replaced the merged subscription \(redacted: id)")
            replaced.task.cancel()
        }
        lastToken += 1
        let token = lastToken
        let chosen = members.filter { urls?.contains($0.url) ?? true }
        var sources: [(URL, Subscription)] = []
        for relay in chosen {
            sources.append((relay.url, try await relay.subscribe(to: filters, id: id)))
        }
        let (updates, continuation) = AsyncStream.makeStream(
            of: SubscriptionUpdate.self,
            bufferingPolicy: .bufferingNewest(max(1, configuration.updateQueueCapacity))
        )
        let merge = SubscriptionMerge(
            relayCount: sources.count,
            capacity: configuration.deduplicationCapacity,
            continuation: continuation,
            log: log
        )
        guard !sources.isEmpty else {
            log.warning("Subscribed \(redacted: id) on no relay: it ends at once")
            merge.endStoredEvents()
            continuation.finish()
            return Subscription(id: id, token: token, updates: updates)
        }
        log.info("Subscribing \(redacted: id) on \(sources.count) relay(s), with \(filters.count) filter(s)")
        let timeout = configuration.storedEventsTimeout
        let task = Task { [weak self, sleep] in
            await merge.run(sources, storedEventsTimeout: timeout, sleep: sleep)
            continuation.finish()
            await self?.forgetMerge(id, token: token)
        }
        continuation.onTermination = { _ in task.cancel() }
        merges[id] = (token, task)
        return Subscription(id: id, token: token, updates: updates)
    }

    /// Closes a subscription on every relay it's open on, and ends its sequence. Does nothing for one already
    /// closed, or replaced by a newer one with the same ID.
    public func unsubscribe(_ subscription: Subscription) {
        guard merges[subscription.id]?.token == subscription.token else {
            log.debug("\(redacted: subscription.id) is closed already, or was replaced")
            return
        }
        log.info("Unsubscribing \(redacted: subscription.id)")
        merges.removeValue(forKey: subscription.id)?.task.cancel()
    }

    private func forgetMerge(_ id: String, token: UInt64) {
        if merges[id]?.token == token {
            merges[id] = nil
        }
    }
}

/// Merges one subscription's updates from several relays: each event once, the end of stored events once.
final class SubscriptionMerge: Sendable {
    private struct State {
        var seen: RecentEventIDs
        var answered: Set<URL> = []
        var hasReachedEnd = false
        /// How many updates the full queue has dropped since the reader last kept up.
        var droppedUpdates = 0
    }

    private let relayCount: Int
    private let continuation: AsyncStream<SubscriptionUpdate>.Continuation
    private let log: Log
    private let state: Mutex<State>

    init(relayCount: Int, capacity: Int, continuation: AsyncStream<SubscriptionUpdate>.Continuation, log: Log) {
        self.relayCount = relayCount
        self.continuation = continuation
        self.log = log
        state = Mutex(State(seen: RecentEventIDs(capacity: capacity)))
    }

    /// Forwards the sources' updates until every source has ended, or the task is cancelled, and sends the end of
    /// stored events when `storedEventsTimeout` passes first.
    func run(
        _ sources: [(URL, Subscription)],
        storedEventsTimeout: Duration,
        sleep: @escaping @Sendable (Duration) async throws -> Void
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
            group.addTask {
                do {
                    try await sleep(storedEventsTimeout)
                    if self.endStoredEvents() {
                        self.log.notice("""
                            Not every relay sent the end of stored events within \(storedEventsTimeout): sending \
                            it anyway
                            """)
                    }
                } catch {}
                return false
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
                return Self.endIfAnswered(&state, relayCount: relayCount)
            case .closed:
                state.answered.insert(url)
                return [update] + Self.endIfAnswered(&state, relayCount: relayCount)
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

    private static func endIfAnswered(_ state: inout State, relayCount: Int) -> [SubscriptionUpdate] {
        guard !state.hasReachedEnd, state.answered.count >= relayCount else { return [] }
        state.hasReachedEnd = true
        return [.endOfStoredEvents]
    }
}
