import Foundation
import NamusKitCore

/// Several relays used together: it publishes to the ones you choose under a ``PublishPlan`` and gives its verdict on
/// their answers, and merges subscriptions across them, delivering each event once.
///
/// Make each ``Relay`` with its own connector and credentials, and hand them to the pool. Each relay reconnects on
/// its own; the pool only spreads the work and merges the results. Given a ``RelayInformationFetcher``, it reads
/// what each relay publishes about itself as it starts, and keeps to those limits as it publishes. It keeps each
/// relay's ``health`` from its answers and its connections, as its ``RelayHealthPolicy`` says, and leaves a relay that
/// rests, or whose writes are paused, out of the work it can do without. Given a way to make a relay, it reaches a
/// relay a publish names that it has none for, such as one the app posted to and has since dropped, through one made
/// for that publish.
///
/// ```swift
/// let pool = RelayPool(relays: urls.map { Relay(url: $0) }, information: RelayInformationFetcher(route: route))
/// await pool.start()
///
/// let result = await pool.publish(event, plan: PublishPlan())
/// if result.verdict != .accepted { keepForLater(event) }
///
/// for await update in try await pool.subscribe(to: [Filter(kinds: [.giftWrap], tags: ["p": [me]])]) {
///     if case .event(let wrap, _) = update { open(wrap) }
/// }
/// ```
///
/// It's the ``RelayService`` an app runs, and code that takes the service runs on it unchanged.
public actor RelayPool: RelayService {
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

        /// The most bytes one message to a relay may hold when the relay publishes no limit, as
        /// ``RelayLimits/maxMessageLength`` gives it: a larger event isn't sent to that relay.
        public var assumedMessageLength: Int

        /// How long before a relay's present time an event may be dated when the relay publishes no window, as
        /// ``RelayLimits/oldestAccepted`` gives it: an event about to be older is made again rather than sent to that
        /// relay. `nil` when an event's age is judged only by a window the relay publishes.
        public var assumedOldestAccepted: Duration?

        /// Creates a configuration.
        ///
        /// - Parameters:
        ///   - storedEventsTimeout: How long to wait for every relay's end of stored events; 10 seconds by default.
        ///   - deduplicationCapacity: How many event IDs each merged subscription remembers; 10,000 by default.
        ///   - updateQueueCapacity: How many updates each merged subscription keeps for its reader; 1,000 by
        ///     default.
        ///   - assumedMessageLength: The most bytes one message may hold for a relay that publishes no limit:
        ///     69,632 by default, which common relays take.
        ///   - assumedOldestAccepted: How long before a relay's present time an event may be dated for a relay that
        ///     publishes no window, as the app knows its relays keep to; none by default, so an event of any age goes
        ///     to such a relay.
        public init(
            storedEventsTimeout: Duration = .seconds(10),
            deduplicationCapacity: Int = 10_000,
            updateQueueCapacity: Int = 1_000,
            assumedMessageLength: Int = 69_632,
            assumedOldestAccepted: Duration? = nil
        ) {
            self.storedEventsTimeout = storedEventsTimeout
            self.deduplicationCapacity = deduplicationCapacity
            self.updateQueueCapacity = updateQueueCapacity
            self.assumedMessageLength = assumedMessageLength
            self.assumedOldestAccepted = assumedOldestAccepted
        }
    }

    /// A subscription merged across relays: the token of the subscribe call that made it, the task merging it, and
    /// each relay's own subscription, by the relay's URL.
    private struct OpenMerge {
        let token: UInt64
        let task: Task<Void, Never>
        let sources: [(URL, Subscription)]
    }

    let configuration: Configuration
    /// The pool's clock, started when the pool was made: its waits go through it.
    let stopwatch: Stopwatch
    /// The device's time, which the pool judges an event's date and expiry against.
    let now: @Sendable () -> Date
    let log: Log
    /// How each relay is doing, as the pool keeps it from every answer to a write and every attempt to connect, on the
    /// pool's clock: rank the relays with it, and set which are exempt, as when a person adds one by hand. `nil` when
    /// the pool keeps no health.
    public nonisolated let health: RelayHealth?
    /// The tasks that follow each started relay's connection for its health, by URL.
    private var healthFollowers: [URL: Task<Void, Never>] = [:]
    /// Reads what each relay publishes about itself, when the pool was given a fetcher.
    let informationFetcher: RelayInformationFetcher?
    /// Makes a relay for a URL a publish names that the pool has none for, when the pool was given a way to.
    let makeRelay: (@Sendable (URL) -> Relay)?
    /// What each relay published about itself, as the pool last read it, by URL.
    var knownInformation: [URL: RelayInformation] = [:]
    /// The reads of relays' information under way, by URL.
    var informationReads: [URL: Task<RelayInformation?, Never>] = [:]
    var members: [Relay]
    private var isStarted = false
    /// The subscriptions merged across relays that are open, by ID.
    private var merges: [String: OpenMerge] = [:]
    private var lastToken: UInt64 = 0
    /// Whether a change to the members or the subscriptions is under way; the others wait their turn, in order.
    private var isChanging = false
    private var waitingChanges: [CheckedContinuation<Void, Never>] = []

    /// Creates a pool of relays, disconnected until ``start()`` is called.
    ///
    /// - Parameters:
    ///   - relays: The relays, one per URL: of several with the same URL, the last is kept.
    ///   - configuration: How the pool merges subscriptions, and the limits it assumes for a relay that publishes none.
    ///   - information: Reads what each relay publishes about itself (NIP-11), on the app's route; none by default,
    ///     and the pool then keeps to ``RelayLimits/conservative`` limits.
    ///   - health: How the pool's ``health`` treats relays that fail and refuse, and which relays it never rests or
    ///     pauses, such as the app's own; the standard policy, with no relay exempt, by default. The health runs on
    ///     the pool's clock, dates on its `now` and logs where it logs. `nil` keeps no health: every relay is used
    ///     whatever it answers.
    ///   - makeRelay: Makes a relay for a URL a publish's plan names that the pool has none for, such as one the app
    ///     posted to and has since dropped, as the app makes the pool's own, on its route: the pool starts it for that
    ///     one publish, keeping to ``RelayLimits/conservative`` limits, and stops it after. None by default, and a plan
    ///     counts such a URL as a relay that didn't answer.
    ///   - clock: The clock the pool's waits go through.
    ///   - now: The device's time, which an event's date and expiry are judged against.
    ///   - log: Where the pool logs, under the category "nostr.pool", with URLs and IDs redacted. Silent by default.
    public init(
        relays: [Relay] = [],
        configuration: Configuration = Configuration(),
        information: RelayInformationFetcher? = nil,
        health: RelayHealthPolicy? = RelayHealthPolicy(),
        makeRelay: (@Sendable (URL) -> Relay)? = nil,
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        var unique: [Relay] = []
        for relay in relays {
            unique.removeAll { $0.url == relay.url }
            unique.append(relay)
        }
        members = unique
        self.configuration = configuration
        informationFetcher = information
        self.health = health.map { RelayHealth(policy: $0, clock: clock, now: now, log: log) }
        self.makeRelay = makeRelay
        stopwatch = Stopwatch(clock)
        self.now = now
        var poolLog = log
        poolLog.category = "nostr.pool"
        self.log = poolLog
    }

    deinit {
        for follower in healthFollowers.values {
            follower.cancel()
        }
    }

    /// The pool's relays, in the order they were added.
    public var relays: [Relay] {
        members
    }

    /// The relay with `url`, if the pool has one.
    public func relay(for url: URL) -> Relay? {
        members.first { $0.url == url }
    }

    /// The URLs of the pool's relays whose connection is open now: none before ``start()`` and after ``stop()``, and
    /// none of those connecting or waiting to try again.
    public func connectedRelays() -> Set<URL> {
        Set(members.filter { $0.state == .open }.map(\.url))
    }

    /// The URLs of the pool's relays that take an event now or once their socket opens: those connected or
    /// connecting, and neither resting nor with their writes paused, as the pool's ``RelayHealth`` says.
    public func relaysTakingEvents() async -> Set<URL> {
        let reachable = members.filter { $0.state == .open || $0.state == .connecting }.map(\.url)
        guard let health else { return Set(reachable) }
        return await health.takingWrites(reachable)
    }

    /// Starts every relay connecting, and the relays added later too, and reads what each publishes about itself.
    public func start() async {
        await beginChange()
        defer { endChange() }
        isStarted = true
        log.info("Starting \(members.count) relay(s)")
        for relay in members {
            followHealth(of: relay)
            await startReadingInformation(of: relay)
            await relay.start()
        }
    }

    /// Disconnects every relay, and stops reading their information.
    public func stop() async {
        await beginChange()
        defer { endChange() }
        isStarted = false
        log.info("Stopping \(members.count) relay(s)")
        stopReadingInformation()
        for follower in healthFollowers.values {
            follower.cancel()
        }
        healthFollowers = [:]
        for relay in members {
            await relay.stop()
        }
    }

    /// Adds a relay, replacing and stopping any with the same URL, and starts it if the pool is started.
    ///
    /// Subscriptions already open stay on the relays they were opened on: the new relay isn't subscribed, and a
    /// replaced one's part of each closes, as ``remove(_:)`` closes it.
    public func add(_ relay: Relay) async {
        await beginChange()
        defer { endChange() }
        let replaced = takeMember(relay.url)
        members.append(relay)
        log.notice("\(public: replaced == nil ? "Added" : "Replaced") the relay \(redacted: relay.url.absoluteString)")
        if let replaced {
            await release(replaced)
        }
        if isStarted {
            followHealth(of: relay)
            await startReadingInformation(of: relay)
            await relay.start()
        }
    }

    /// Removes and stops the relay with `url`, if the pool has one.
    ///
    /// The pool's subscriptions on it close first: each merged subscription's reader is told it closed, with
    /// ``SubscriptionUpdate/closed(_:relay:)``, and the end of stored events no longer waits for it.
    public func remove(_ url: URL) async {
        await beginChange()
        defer { endChange() }
        guard let removed = takeMember(url) else {
            log.debug("No relay \(redacted: url.absoluteString) to remove")
            return
        }
        log.notice("Removed the relay \(redacted: url.absoluteString)")
        await release(removed)
    }

    /// Closes the pool's subscriptions on `relay`, which left the pool, so no merged subscription waits for it, and
    /// stops it.
    private func release(_ relay: Relay) async {
        let sources = merges.values.flatMap { merge in
            merge.sources.compactMap { url, source in url == relay.url ? source : nil }
        }
        if !sources.isEmpty {
            let url = relay.url.absoluteString
            log.debug("Closing \(sources.count) subscription(s) on \(redacted: url), which left the pool")
        }
        for source in sources {
            await relay.unsubscribe(source)
        }
        await relay.stop()
    }

    /// Removes the relay with `url` from the members, with what the pool read of its information, and returns it.
    private func takeMember(_ url: URL) -> Relay? {
        guard let index = members.firstIndex(where: { $0.url == url }) else { return nil }
        forgetInformation(of: url)
        healthFollowers.removeValue(forKey: url)?.cancel()
        return members.remove(at: index)
    }

    /// Follows `relay`'s connection for its health, from its state now, when the pool keeps its relays' health.
    private func followHealth(of relay: Relay) {
        guard let health, healthFollowers[relay.url] == nil else { return }
        healthFollowers[relay.url] = health.follow(relay.stateUpdates(), of: relay.url)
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
    /// It publishes under a plan of the chosen relays, any one of them enough, as ``publish(_:plan:)`` does, and
    /// keeps only each relay's answer: so a relay that would refuse the event, as its published limits say, isn't sent
    /// it, and has no answer here, nor has one the pool's health defers it at.
    ///
    /// - Parameters:
    ///   - event: The event to publish.
    ///   - urls: The relays to publish to; every relay of the pool by default. URLs the pool has no relay for, and
    ///     makes none for, are left out of the result.
    /// - Returns: Each outcome, by the URL of the relay it was sent to.
    @available(*, deprecated, message: "Use publish(_:plan:), whose result holds each relay's answer and the verdict")
    public func publish(_ event: Event, to urls: Set<URL>? = nil) async -> [URL: PublishOutcome] {
        await publish(event, plan: PublishPlan(relays: urls)).outcomes
    }

    /// Subscribes on the chosen relays to the events that match any of `filters`, merged: each event comes once,
    /// whichever relays send it, and the end of stored events comes once, when every relay has sent it or closed the
    /// subscription, or after ``Configuration/storedEventsTimeout``. A relay the pool's ``health`` says rests when the
    /// subscription starts is subscribed on too, but the end of stored events doesn't wait for it, unless every chosen
    /// relay rests: what it sends once it answers again comes as it arrives. A subscription with no time limit,
    /// ``subscribe(to:on:id:storedEventsTimeout:)``, waits for it too.
    ///
    /// The subscription has the same ID on every relay, and a relay that leaves the pool has closed it. It ends when
    /// every relay has closed it, when it's no longer iterated, or with ``unsubscribe(_:)``. A filter with a
    /// ``Filter/search`` goes only to the relays that list NIP-50 in their information, and the others are sent the
    /// rest of the filters; the pool first waits for the information it hasn't read yet, at most
    /// ``Configuration/storedEventsTimeout``, and takes a relay whose information hasn't come by then as one that
    /// doesn't search.
    ///
    /// With a cursor, each relay is asked only for the events since where the cursor has read it to, and the cursor
    /// moves on at each relay's own end of stored events, as ``ReadCursor`` says: a relay slow to send them, or gone,
    /// keeps its own place. No request waits for a relay's information: each end is judged by what the relay publishes
    /// it sends, as the pool has read it when the end comes, and an end that comes before the pool's first read of it
    /// ends is judged once it does, the cursor staying where it was till then.
    ///
    /// - Parameters:
    ///   - filters: Which events to deliver: those matching any of them.
    ///   - urls: The relays to subscribe on; every relay of the pool by default.
    ///   - id: The subscription's ID, at most 64 characters; a random one by default.
    ///   - cursor: Where to read each relay on from, and to keep how far reading gets; none by default.
    /// - Throws: ``NostrError/invalidSubscriptionID`` for an empty or overlong ID.
    public func subscribe(
        to filters: [Filter],
        on urls: Set<URL>? = nil,
        id: String? = nil,
        resume cursor: ReadCursor? = nil
    ) async throws(NostrError) -> Subscription {
        try await subscribe(
            to: filters,
            on: urls,
            id: id,
            resume: cursor,
            dropsExpiredEvents: true,
            storedEventsTimeout: configuration.storedEventsTimeout
        )
    }

    /// Subscribes as ``subscribe(to:on:id:resume:)`` does, with the end of stored events waiting for every relay as
    /// long as `storedEventsTimeout` says, in place of the pool's ``Configuration/storedEventsTimeout``.
    ///
    /// With no time limit, the end of stored events comes only once every relay has sent it or closed the
    /// subscription, however long that takes, one the pool's ``health`` says rests included: so code that writes over
    /// what the relays hold, such as a person's newest list, writes only once each relay has shown its copy. A relay
    /// that can't be reached holds it up until it can, or until it leaves the pool, which closes its part.
    ///
    /// ```swift
    /// let lists = try await pool.subscribe(to: [Filter(authors: [me], kinds: [.muteList])], storedEventsTimeout: nil)
    /// ```
    ///
    /// - Parameters:
    ///   - filters: Which events to deliver: those matching any of them.
    ///   - urls: The relays to subscribe on; every relay of the pool by default.
    ///   - id: The subscription's ID, at most 64 characters; a random one by default.
    ///   - storedEventsTimeout: How long the end of stored events waits for every relay; nil to wait however long.
    /// - Throws: ``NostrError/invalidSubscriptionID`` for an empty or overlong ID.
    public func subscribe(
        to filters: [Filter],
        on urls: Set<URL>? = nil,
        id: String? = nil,
        storedEventsTimeout: Duration?
    ) async throws(NostrError) -> Subscription {
        try await subscribe(
            to: filters,
            on: urls,
            id: id,
            resume: nil,
            dropsExpiredEvents: true,
            storedEventsTimeout: storedEventsTimeout
        )
    }

    /// Subscribes as ``subscribe(to:on:id:resume:)`` does, with the end of stored events waiting for every relay as
    /// long as `storedEventsTimeout` says; with `dropsExpiredEvents` off, every relay delivers the expired events it
    /// sends too, whatever its configuration, as a fetch reads them to judge whether an answer is whole.
    func subscribe( // swiftlint:disable:this function_parameter_count - every subscribe's parts, in one body
        to filters: [Filter],
        on urls: Set<URL>?,
        id: String?,
        resume cursor: ReadCursor?,
        dropsExpiredEvents: Bool,
        storedEventsTimeout: Duration?
    ) async throws(NostrError) -> Subscription {
        let id = id ?? SubscriptionID.random()
        do throws(NostrError) {
            try SubscriptionID.validate(id)
        } catch {
            log.warning("Refused a subscription whose ID is empty or too long")
            throw error
        }
        if filters.contains(where: { $0.search != nil }) { await settleInformation(among: urls) }
        await beginChange()
        defer { endChange() }
        if let replaced = merges.removeValue(forKey: id) {
            log.debug("Replaced the merged subscription \(redacted: id)")
            replaced.task.cancel()
        }
        lastToken += 1
        let token = lastToken
        let chosen = readers(of: filters, among: urls)
        let awaited = await awaitedRelays(of: chosen.map(\.relay), for: id, within: storedEventsTimeout)
        let sources = try await subscribeEach(
            of: chosen,
            to: filters,
            id: id,
            resume: cursor,
            dropsExpiredEvents: dropsExpiredEvents
        )
        let (updates, continuation) = AsyncStream.makeStream(
            of: SubscriptionUpdate.self,
            bufferingPolicy: .bufferingNewest(max(1, configuration.updateQueueCapacity))
        )
        let merge = SubscriptionMerge(
            awaiting: awaited,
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
        let task = Task { [weak self, stopwatch] in
            await merge.run(sources, storedEventsTimeout: storedEventsTimeout, stopwatch: stopwatch)
            continuation.finish()
            await self?.forgetMerge(id, token: token)
        }
        continuation.onTermination = { _ in task.cancel() }
        merges[id] = OpenMerge(token: token, task: task, sources: sources)
        return Subscription(id: id, token: token, updates: updates)
    }

    /// Subscribes each of `readers` to what it reads of `filters` under `id`, dropping the expired events it sends as
    /// its configuration says, unless `dropsExpiredEvents` is off; returns each relay's URL with its subscription.
    private func subscribeEach(
        of readers: [(relay: Relay, searches: Bool)],
        to filters: [Filter],
        id: String,
        resume cursor: ReadCursor?,
        dropsExpiredEvents: Bool
    ) async throws(NostrError) -> [(URL, Subscription)] {
        var sources: [(URL, Subscription)] = []
        for (relay, searches) in readers {
            sources.append((relay.url, try await relay.subscribe(
                to: Self.filters(filters, readBy: searches) ?? filters,
                id: id,
                resume: cursor,
                dropsExpiredEvents: dropsExpiredEvents && relay.configuration.dropsExpiredEvents
            )))
        }
        return sources
    }

    /// Those of `relays` a subscription with `id` waits for the stored events of, as long as `storedEventsTimeout`
    /// says: every one when it has no time limit, so code that writes over what the relays hold has seen each relay's
    /// copy; else those the pool's health doesn't say rest, or every one when they all rest.
    private func awaitedRelays(
        of relays: [Relay],
        for id: String,
        within storedEventsTimeout: Duration?
    ) async -> Set<URL> {
        let urls = relays.map(\.url)
        guard storedEventsTimeout != nil, let health else { return Set(urls) }
        let awaited = await health.awaitedByReads(urls)
        if awaited.count < urls.count {
            let resting = urls.count - awaited.count
            log.debug("Not waiting for the stored events of \(resting) resting relay(s) on \(redacted: id)")
        }
        return awaited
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
