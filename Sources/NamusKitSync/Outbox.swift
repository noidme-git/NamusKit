import Foundation
import NamusKitCore

/// Holds what an app has to send, such as messages and receipts, and sends each item until it gets to its
/// destination, across one or more transports.
///
/// - **Routes.** Each item goes by the first of the outbox's ``Transport``s that can carry it now, in the order the
///   outbox was given them, and falls back to the next when one refuses it or is rate limited.
/// - **Sent once.** An item that no transport accepts is tried again after a backoff, until the transports have
///   refused it as often as the ``Policy`` allows. Once a transport accepts it, the outbox doesn't send it again,
///   except as the policy says: to back up a direct link that doesn't keep what it accepts, and once more after a long
///   wait without a delivery receipt. ``resend(to:)`` asks for another copy.
/// - **Receipts.** ``acknowledge(_:from:as:)`` moves an item to delivered or read. Receipts that repeat, come out of
///   order or come before their item change nothing they shouldn't.
/// - **States.** Every change in an item's ``DeliveryState`` comes through ``updates()``, for the screens that show
///   it.
/// - **Order and pacing.** Items to one destination go one at a time, those of one priority in the order they were
///   added, and a ``Budget`` paces sends with the most urgent items first.
/// - **Relaunches.** Items are saved in a `FileStore` from NamusKitCore, so a relaunch goes on where the last run left
///   off.
///
/// ```swift
/// let outbox = Outbox(
///     transports: [nearbyLink, server],
///     store: DiskFileStore(
///         directory: .applicationSupportDirectory.appending(path: "Outbox"),
///         protection: .completeUntilFirstUserAuthentication
///     ),
///     budget: Outbox.Budget(burst: 30, perSecond: 1.5, reserves: [.low: 10]),
///     log: log
/// )
/// try await outbox.start()
///
/// await outbox.add(Outbox.Item(id: message.id, destination: contact.id, payload: sealed, priority: .high))
///
/// for await update in await outbox.updates() {
///     conversation.setState(update.state, ofMessage: update.id)
/// }
/// ```
///
/// Tell the outbox when things change: ``acknowledge(_:from:as:)`` when a receipt comes, and ``retry(for:)`` when a
/// transport may have come up, such as when the network returns, so that waiting items go at once.
public actor Outbox {
    /// How many finished items the outbox remembers the outcome of, for receipts that repeat or come late, and
    /// receipts that come before their items.
    static let rememberedOutcomeCount = 2_048

    private let transports: [any Transport]
    /// Whether each transport keeps what it accepts.
    private let keepsAccepted: [Bool]
    /// Each transport's type name, for the log.
    private let transportNames: [String]
    /// Whether any transport keeps what it accepts, so that an item a direct link took can fall back to it.
    private let canFallBack: Bool
    private let files: EntryFiles
    private let policy: Policy
    private let timeline: Timeline
    private let now: @Sendable () -> Date
    private let log: Log?

    /// The items the outbox holds.
    private(set) var entries: [Key: Entry] = [:]
    /// The items that left the outbox lately, delivered, read or failed, and those receipts named before they came.
    private var recentKeys = RecentKeys<Key>(capacity: Outbox.rememberedOutcomeCount)
    /// The state each of ``recentKeys`` ended in.
    private var recentStates: [Key: DeliveryState] = [:]
    private var bucket: TokenBucket?
    /// When each rate-limited transport may be sent to again, by its index.
    private var pausedUntil: [Int: Duration] = [:]
    /// The send under way to each destination, by its ID. A destination stays busy until its transport returns, even
    /// when the send's item has left the outbox.
    private var inFlight: [String: UInt64] = [:]
    /// The sends under way, by their IDs.
    private var sendTasks: [UInt64: Task<Void, Never>] = [:]
    private var lastSendID: UInt64 = 0
    private var nextSequence: UInt64 = 0
    private var isRunning = false
    /// Whether the items an earlier run saved have been loaded.
    private var isLoaded = false
    /// Destinations whose items were all cancelled before the saved items were loaded.
    private var destinationsCancelledBeforeLoading: Set<String> = []
    private var timer: Task<Void, Never>?
    private var timerMark: Duration?
    private var subscribers: [UInt64: AsyncStream<Update>.Continuation] = [:]
    private var lastSubscriberID: UInt64 = 0

    /// Creates an outbox. It sends nothing until ``start()``.
    ///
    /// - Parameters:
    ///   - transports: The ways items can go, in the order they're tried: each item goes by the first that can carry
    ///     it, and falls back to the next.
    ///   - store: Where items are saved, so a relaunch goes on with them. On iOS, protect its files until the first
    ///     unlock, so the outbox can work in the background.
    ///   - directory: The directory of `store` the outbox keeps its items in; one of its own.
    ///   - policy: When items are sent again, and when the outbox gives up on them.
    ///   - budget: How fast the outbox may send; nil sends as fast as items come.
    ///   - clock: The clock that times backoffs, pacing and deadlines.
    ///   - now: The date saved with each item, which its expiry and its redelivery run from, so they outlast a
    ///     relaunch.
    ///   - log: Where the outbox writes what happens to items, under its own category, with their IDs and
    ///     destinations redacted; nil writes nothing.
    public init(
        transports: [any Transport],
        store: some FileStore,
        directory: String = "outbox",
        policy: Policy = .standard,
        budget: Budget? = nil,
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log? = nil
    ) {
        precondition(!directory.isEmpty, "An outbox keeps its items in a directory of its own.")
        self.transports = transports
        keepsAccepted = transports.map { $0.keepsAcceptedItems }
        transportNames = transports.map { String(describing: type(of: $0)) }
        canFallBack = transports.contains { $0.keepsAcceptedItems }
        files = EntryFiles(store: store, directory: directory)
        self.policy = policy
        let timeline = Timeline(clock)
        self.timeline = timeline
        self.now = now
        self.log = log.map { log in
            var log = log
            log.category = "outbox"
            return log
        }
        bucket = budget.map { TokenBucket($0, at: timeline.now) }
    }

    deinit {
        timer?.cancel()
        for task in sendTasks.values {
            task.cancel()
        }
        for continuation in subscribers.values {
            continuation.finish()
        }
    }

    // MARK: Running

    /// Loads the items an earlier run saved, and starts sending.
    ///
    /// Call it once the app can read its files: on iOS, after the device has been unlocked since it started, for a
    /// store whose files are protected until then. Items added and receipts acknowledged before it are kept, and
    /// merged with what it loads. Calling it while the outbox runs does nothing.
    ///
    /// - Throws: The store's error when the saved items can't be read, such as `CoreError.locked` while the device is
    ///   locked. The outbox doesn't start; call this again later.
    public func start() throws {
        guard !isRunning else { return }
        if !isLoaded {
            try loadSavedEntries()
            isLoaded = true
        }
        isRunning = true
        step()
    }

    /// Stops sending. Sends under way finish, and what they report is kept; nothing else goes until ``start()``.
    ///
    /// Items can still be added, cancelled and acknowledged while the outbox is stopped.
    public func stop() {
        isRunning = false
        schedule(at: nil)
    }

    // MARK: Items

    /// Adds an item, which goes as soon as a transport can carry it and the budget allows.
    ///
    /// An item the outbox holds already, by its ID and destination, is left as it is, so an item is sent once
    /// however often it's added. One whose delivery or read receipt came first is reported delivered or read at once
    /// and never sent. One that failed is sent afresh.
    ///
    /// When the outbox already holds the policy's most items for the destination, the least urgent of the others,
    /// the oldest first, is pushed out and fails as evicted.
    public func add(_ item: Item) {
        let key = Key(item)
        guard entries[key] == nil else { return }
        if let state = recentStates[key], state >= .delivered {
            publish(Update(id: item.id, destination: item.destination, state: state))
            return
        }
        let entry = Entry(item: item, sequence: nextSequence, addedAt: now())
        nextSequence &+= 1
        entries[key] = entry
        save(entry)
        log?.debug("Added \(redacted: item.id) for \(redacted: item.destination)")
        publish(update(key, .queued))
        makeRoom(besides: key)
        step()
    }

    /// Takes an item out of the outbox: it isn't sent again, and no update reports it.
    ///
    /// A transport that accepted it already may still deliver it, and its receipts are still reported. Does nothing
    /// when the outbox doesn't hold the item.
    ///
    /// - Parameters:
    ///   - id: The item's identifier.
    ///   - destination: The item's destination.
    public func cancel(_ id: String, to destination: String) {
        let key = Key(destination: destination, id: id)
        guard entries[key] != nil else {
            if !isLoaded {
                removeFile(key)
            }
            return
        }
        forget(key)
        log?.debug("Cancelled \(redacted: id) for \(redacted: destination)")
        step()
    }

    /// Takes every item for `destination` out of the outbox, as when a conversation is deleted or a person blocked:
    /// none is sent again, and no update reports them.
    public func cancelAll(to destination: String) {
        let keys = entries.keys.filter { $0.destination == destination }
        for key in keys {
            forget(key)
        }
        if !isLoaded {
            destinationsCancelledBeforeLoading.insert(destination)
        }
        log?.debug("Cancelled \(keys.count) items for \(redacted: destination)")
        step()
    }

    /// Moves an item on by a receipt from its destination: delivered, or read.
    ///
    /// Only a receipt from the item's own destination counts, so check who sent a receipt before passing it on: from
    /// anyone else, the same ID names another item. A receipt that repeats one already counted, or comes after a
    /// further one, changes nothing, and one for an item that failed still counts: a copy got there after all.
    ///
    /// A receipt for an item the outbox no longer holds, such as one that was delivered before a relaunch, is
    /// reported as it is, so a screen can show it. And an item added after its receipt came is reported delivered at
    /// once and never sent.
    ///
    /// - Parameters:
    ///   - id: The identifier the receipt names.
    ///   - destination: Who sent the receipt: the destination of the item it's for.
    ///   - receipt: What the receipt says.
    public func acknowledge(_ id: String, from destination: String, as receipt: Receipt) {
        let key = Key(destination: destination, id: id)
        let state = receipt.state
        if entries[key] != nil {
            forget(key)
        } else {
            if let previous = recentStates[key], previous >= state {
                return
            }
            if !isLoaded {
                removeFile(key)
            }
        }
        remember(state, for: key)
        log?.debug("\(redacted: id) for \(redacted: destination) is \(public: state.logName)")
        publish(update(key, state))
        step()
    }

    /// Tries at once the items that wait to be tried again, without waiting out their backoff.
    ///
    /// Call it when a transport may have come up, such as when the network comes back or a device connects. Items a
    /// transport accepted aren't sent again; see ``resend(to:)``.
    ///
    /// - Parameter destination: The destination whose items to try, or nil, the default, for every destination.
    public func retry(for destination: String? = nil) {
        for (key, entry) in entries where destination.map({ $0 == key.destination }) ?? true {
            guard entry.retryMark != nil || entry.routeWaits > 0 else { continue }
            entries[key]?.retryMark = nil
            entries[key]?.routeWaits = 0
        }
        step()
    }

    /// Sends every undelivered item for `destination` once more, those a transport accepted included.
    ///
    /// Use it when copies already accepted may not get there, or a better way to the destination came up: its keys
    /// changed, so what was sealed to the old ones can't be opened, or a direct link to it connected, which delivers
    /// before it fetches from a server. Items not yet accepted are tried at once. The copies go through the
    /// transports in their usual order, and after the items waiting for their first send.
    public func resend(to destination: String) {
        for (key, entry) in entries where key.destination == destination {
            var entry = entry
            entry.retryMark = nil
            entry.routeWaits = 0
            if entry.state == .accepted, !entry.isResendRequested {
                entry.isResendRequested = true
                save(entry)
            }
            entries[key] = entry
        }
        log?.debug("Sending again what's undelivered for \(redacted: destination)")
        step()
    }

    /// The state of an item: one the outbox holds, or one that left it lately. Nil for an item it doesn't know.
    ///
    /// - Parameters:
    ///   - id: The item's identifier.
    ///   - destination: The item's destination.
    public func state(of id: String, to destination: String) -> DeliveryState? {
        let key = Key(destination: destination, id: id)
        return entries[key]?.state ?? recentStates[key]
    }

    /// A stream of every change in an item's state from now on, in the order they happen.
    ///
    /// Each call makes a stream of its own, so several screens can follow the outbox at once. A stream ends when the
    /// task iterating it is cancelled, or when the outbox is released.
    public func updates() -> AsyncStream<Update> {
        let (stream, continuation) = AsyncStream.makeStream(of: Update.self)
        lastSubscriberID &+= 1
        let id = lastSubscriberID
        subscribers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            guard let self else { return }
            Task { await self.unsubscribe(id) }
        }
        return stream
    }

    /// Erases every item, saved or not, and the outcomes the outbox remembers, as for a data wipe. Sends under way
    /// are cancelled, and no update reports the items.
    ///
    /// - Throws: The store's error when the saved items can't be removed. The items are gone from memory either way;
    ///   call this again to remove the saved ones.
    public func removeAll() throws {
        for task in sendTasks.values {
            task.cancel()
        }
        entries = [:]
        recentKeys.removeAll()
        recentStates = [:]
        destinationsCancelledBeforeLoading = []
        try files.removeAll()
        isLoaded = true
        log?.notice("Removed every item")
        step()
    }

    // MARK: Sending

    /// The item an outbox is about to send, with why and how urgently.
    private struct Candidate: Sendable {
        let key: Key
        let reason: SendReason
        let priority: Priority
        let addedAt: Date
        let sequence: UInt64

        /// Whether this goes before `other`: more urgent, or as urgent and added earlier.
        func precedes(_ other: Candidate) -> Bool {
            if priority != other.priority {
                return priority > other.priority
            }
            if addedAt != other.addedAt {
                return addedAt < other.addedAt
            }
            if sequence != other.sequence {
                return sequence < other.sequence
            }
            return (key.destination, key.id) < (other.key.destination, other.key.id)
        }
    }

    /// What one try at sending an item came to.
    private struct AttemptReport {
        /// The transport that accepted the item, by its index.
        var acceptedBy: Int?
        /// Whether a transport refused it.
        var wasRefused = false
        /// Whether a transport said it's rate limited.
        var wasRateLimited = false
        /// Whether any transport was asked to send it.
        var hasSent = false
        /// Whether the try stopped because the item left the outbox, or its task was cancelled.
        var isAbandoned = false
    }

    /// Fails what has expired, starts a send for each destination that has an item due and no send under way, the
    /// most urgent first while the budget lasts, and sets the timer for when something is next due.
    private func step() {
        guard isRunning else { return }
        let date = now()
        let mark = timeline.now
        expireEntries(at: date)

        var heads: [String: Candidate] = [:]
        for (key, entry) in entries where inFlight[key.destination] == nil {
            guard let reason = entry.sendReason(at: date, policy: policy), isRoutable(reason) else { continue }
            if let retryMark = entry.retryMark, retryMark > mark { continue }
            let candidate = Candidate(
                key: key,
                reason: reason,
                priority: entry.priority(for: reason),
                addedAt: entry.addedAt,
                sequence: entry.sequence
            )
            if let head = heads[key.destination], head.precedes(candidate) { continue }
            heads[key.destination] = candidate
        }

        var blocked: Candidate?
        for candidate in heads.values.sorted(by: { $0.precedes($1) }) {
            if bucket != nil, bucket?.take(for: candidate.priority, at: mark) != true {
                blocked = candidate
                break
            }
            startSend(candidate, at: mark)
        }
        scheduleWake(date: date, mark: mark, blocked: blocked)
    }

    /// Starts a task that tries to send `candidate`'s item through its route.
    private func startSend(_ candidate: Candidate, at mark: Duration) {
        lastSendID &+= 1
        let sendID = lastSendID
        entries[candidate.key]?.sendID = sendID
        inFlight[candidate.key.destination] = sendID
        let route = transportIndices(for: candidate.reason).filter { index in
            pausedUntil[index].map { $0 <= mark } ?? true
        }
        sendTasks[sendID] = Task { [weak self] in
            await self?.attempt(sendID: sendID, key: candidate.key, reason: candidate.reason, route: route)
        }
    }

    /// Offers the item to each transport of `route` in turn until one accepts it, then records what came of it.
    private func attempt(sendID: UInt64, key: Key, reason: SendReason, route: [Int]) async {
        var report = AttemptReport()
        for index in route {
            guard let item = currentItem(key, sendID: sendID) else {
                report.isAbandoned = true
                break
            }
            let transport = transports[index]
            guard await transport.canCarry(item) else { continue }
            guard currentItem(key, sendID: sendID) != nil else {
                report.isAbandoned = true
                break
            }
            // Another send may have found it rate limited meanwhile.
            if let pause = pausedUntil[index], pause > timeline.now { continue }
            noteSending(key)
            log?.debug("Sending \(redacted: key.id) for \(redacted: key.destination) by \(public: transportNames[index])")
            report.hasSent = true
            switch await transport.send(item) {
            case .accepted:
                report.acceptedBy = index
            case .refused:
                report.wasRefused = true
                log?.debug("\(public: transportNames[index]) refused \(redacted: key.id)")
            case .rateLimited(let retryAfter):
                report.wasRateLimited = true
                pause(index, for: retryAfter, at: timeline.now)
            }
            if report.acceptedBy != nil { break }
        }
        finish(sendID: sendID, key: key, reason: reason, report: report)
    }

    /// The item under `key` while the send `sendID` is still its send and hasn't been cancelled.
    private func currentItem(_ key: Key, sendID: UInt64) -> Item? {
        guard !Task.isCancelled, let entry = entries[key], entry.sendID == sendID else { return nil }
        return entry.item
    }

    /// Records that `key`'s item is being handed to a transport, the first time it is.
    private func noteSending(_ key: Key) {
        guard var entry = entries[key], entry.state == .queued else { return }
        entry.state = .sending
        entries[key] = entry
        save(entry)
        publish(update(key, .sending))
    }

    /// Records what a try at sending came to: the item accepted, or when it's tried again, or that it failed.
    private func finish(sendID: UInt64, key: Key, reason: SendReason, report: AttemptReport) {
        sendTasks[sendID] = nil
        if inFlight[key.destination] == sendID {
            inFlight[key.destination] = nil
        }
        let mark = timeline.now
        if !report.hasSent {
            bucket?.giveBack(at: mark)
        }
        guard var entry = entries[key], entry.sendID == sendID else {
            step()
            return
        }
        entry.sendID = nil
        if let index = report.acceptedBy {
            let wasAccepted = entry.state == .accepted
            accept(&entry, by: index, for: reason, at: now())
            entries[key] = entry
            save(entry)
            log?.debug("\(public: transportNames[index]) accepted \(redacted: key.id) for \(redacted: key.destination)")
            if !wasAccepted {
                publish(update(key, .accepted))
            }
        } else if report.wasRefused {
            entry.attempts += 1
            if reason == .first, entry.attempts >= max(1, policy.maximumAttempts) {
                entries[key] = entry
                fail(key, .refused)
            } else {
                entry.retryMark = mark + retryDelay(beforeRetry: entry.attempts + entry.routeWaits)
                entries[key] = entry
                save(entry)
            }
        } else if report.wasRateLimited {
            entry.retryMark = earliestPauseEnd(for: reason, after: mark)
                ?? mark + retryDelay(beforeRetry: entry.attempts + entry.routeWaits + 1)
            entries[key] = entry
        } else {
            // No transport could carry it, or the try stopped early: wait, and look again.
            entry.routeWaits += 1
            let backoffMark = mark + retryDelay(beforeRetry: entry.attempts + entry.routeWaits)
            entry.retryMark = min(backoffMark, earliestPauseEnd(for: reason, after: mark) ?? backoffMark)
            entries[key] = entry
            if !report.isAbandoned {
                log?.debug("No transport can carry \(redacted: key.id) for \(redacted: key.destination) now")
            }
        }
        step()
    }

    /// Records that the transport at `index` accepted the item `entry` holds, sent for `reason`.
    private func accept(_ entry: inout Entry, by index: Int, for reason: SendReason, at date: Date) {
        entry.attempts = 0
        entry.routeWaits = 0
        entry.retryMark = nil
        entry.state = max(entry.state, .accepted)
        if reason == .resend {
            entry.isResendRequested = false
        }
        guard keepsAccepted[index] else {
            // A direct link: wait for the delivery receipt, and fall back if it doesn't come.
            entry.handedOverAt = date
            return
        }
        if reason == .redelivery {
            entry.isRedelivered = true
        } else {
            entry.heldSince = date
            entry.handedOverAt = nil
            if reason == .resend {
                entry.isRedelivered = false
            }
        }
    }

    /// The indices of the transports an item sent for `reason` may go by: all of them for a first send or one asked
    /// for, those that keep what they accept to back up a direct link or to redeliver.
    private func transportIndices(for reason: SendReason) -> [Int] {
        switch reason {
        case .first, .resend: Array(transports.indices)
        case .fallback, .redelivery: transports.indices.filter { keepsAccepted[$0] }
        }
    }

    /// Whether an item sent for `reason` has a transport to go by: a fallback or a redelivery needs one that keeps
    /// what it accepts. Without one, a direct link's items wait for their receipts, or for ``resend(to:)``.
    private func isRoutable(_ reason: SendReason) -> Bool {
        switch reason {
        case .first, .resend: true
        case .fallback, .redelivery: canFallBack
        }
    }

    /// When the first rate-limited transport an item sent for `reason` may go by is free again, if one is.
    private func earliestPauseEnd(for reason: SendReason, after mark: Duration) -> Duration? {
        transportIndices(for: reason).compactMap { pausedUntil[$0] }.filter { $0 > mark }.min()
    }

    /// Leaves the transport at `index` alone for `retryAfter`, and empties the budget.
    private func pause(_ index: Int, for retryAfter: Duration?, at mark: Duration) {
        let wait = max(.zero, retryAfter ?? policy.backoff.initialDelay)
        pausedUntil[index] = max(pausedUntil[index] ?? mark, mark + wait)
        bucket?.empty(at: mark)
        log?.notice("\(public: transportNames[index]) is rate limited for \(wait)")
    }

    /// The wait before retry number `retry` of an item, never shorter than a millisecond, so an item that no
    /// transport can carry is never tried in a tight loop.
    private func retryDelay(beforeRetry retry: Int) -> Duration {
        max(.milliseconds(1), policy.backoff.delay(beforeRetry: retry, randomUnit: Double.random(in: 0..<1)))
    }

    // MARK: Deadlines

    /// Fails every item that wasn't delivered by its deadline.
    private func expireEntries(at date: Date) {
        for (key, entry) in entries where date >= entry.deadline(expiry: policy.expiry) {
            fail(key, .expired)
        }
    }

    /// Sets the timer for the next moment something is due: a deadline, a retry, a fallback or a redelivery, or a
    /// send the budget held back.
    private func scheduleWake(date: Date, mark: Duration, blocked: Candidate?) {
        var next: Duration?
        func consider(_ candidate: Duration) {
            next = min(next ?? candidate, candidate)
        }
        func markOf(_ due: Date) -> Duration {
            mark + .seconds(max(0, due.timeIntervalSince(date)))
        }
        for entry in entries.values {
            consider(markOf(entry.deadline(expiry: policy.expiry)))
            guard entry.sendID == nil else { continue }
            if let retryMark = entry.retryMark, retryMark > mark {
                consider(retryMark)
            }
            if canFallBack, let due = entry.dueDate(policy: policy), due > date {
                consider(markOf(due))
            }
        }
        if let blocked, let bucket {
            consider(bucket.nextSend(for: blocked.priority, at: mark))
        }
        schedule(at: next)
    }

    /// Runs ``step()`` at `mark`, in place of any timer set before; nil sets none.
    private func schedule(at mark: Duration?) {
        guard mark != timerMark else { return }
        timer?.cancel()
        timerMark = mark
        guard let mark else {
            timer = nil
            return
        }
        timer = Task { [weak self, timeline] in
            do {
                try await timeline.sleep(until: mark)
            } catch {
                return
            }
            await self?.timerFired(at: mark)
        }
    }

    private func timerFired(at mark: Duration) {
        guard timerMark == mark else { return }
        timer = nil
        timerMark = nil
        step()
    }

    // MARK: Bookkeeping

    /// Makes room for `key`'s item when its destination holds more than the policy allows, pushing out the least
    /// urgent of the others, the oldest first.
    private func makeRoom(besides key: Key) {
        let limit = max(1, policy.maximumItemsPerDestination)
        let others = entries.values.filter { $0.item.destination == key.destination && $0.key != key }
        guard others.count >= limit else { return }
        let victims = others
            .sorted { ($0.item.priority, $0.addedAt, $0.sequence) < ($1.item.priority, $1.addedAt, $1.sequence) }
            .prefix(others.count - limit + 1)
        for victim in victims {
            fail(victim.key, .evicted)
        }
    }

    /// Gives up on `key`'s item.
    private func fail(_ key: Key, _ reason: DeliveryState.FailureReason) {
        guard entries[key] != nil else { return }
        forget(key)
        let state = DeliveryState.failed(reason)
        remember(state, for: key)
        log?.notice("\(redacted: key.id) for \(redacted: key.destination) failed: \(public: state.logName)")
        publish(update(key, state))
    }

    /// Takes `key`'s item out of the outbox and off the store, and cancels its send. The send's destination stays
    /// busy until its transport returns.
    private func forget(_ key: Key) {
        guard let entry = entries.removeValue(forKey: key) else { return }
        if let sendID = entry.sendID {
            sendTasks[sendID]?.cancel()
        }
        removeFile(key)
    }

    /// Remembers the state `key`'s item ended in, forgetting the oldest such state when memory is full.
    private func remember(_ state: DeliveryState, for key: Key) {
        if let forgotten = recentKeys.insert(key).forgotten {
            recentStates[forgotten] = nil
        }
        recentStates[key] = state
    }

    private func update(_ key: Key, _ state: DeliveryState) -> Update {
        Update(id: key.id, destination: key.destination, state: state)
    }

    private func publish(_ update: Update) {
        for continuation in subscribers.values {
            continuation.yield(update)
        }
    }

    private func unsubscribe(_ id: UInt64) {
        subscribers[id] = nil
    }

    // MARK: Saving

    private func save(_ entry: Entry) {
        do {
            try files.save(entry)
        } catch {
            log?.warning("Couldn't save \(redacted: entry.item.id) for \(redacted: entry.item.destination): \(error)")
        }
    }

    private func removeFile(_ key: Key) {
        do {
            try files.remove(key)
        } catch {
            log?.warning("Couldn't remove the saved \(redacted: key.id) for \(redacted: key.destination): \(error)")
        }
    }

    private func removeFile(named name: String) {
        do {
            try files.remove(named: name)
        } catch {
            log?.warning("Couldn't remove a saved item: \(error)")
        }
    }

    /// Takes in the items an earlier run saved, besides those this run added, finished or cancelled already.
    private func loadSavedEntries() throws {
        var loadedCount = 0
        for file in try files.loadAll() {
            switch file.content {
            case .entry(let entry):
                let key = entry.key
                let name = EntryFiles.name(for: key)
                if entries[key] != nil {
                    // Added again in this run, and saved under its own name.
                    if file.name != name {
                        removeFile(named: file.name)
                    }
                    continue
                }
                if recentStates[key] != nil || destinationsCancelledBeforeLoading.contains(key.destination) {
                    removeFile(named: file.name)
                    continue
                }
                entries[key] = entry
                nextSequence = max(nextSequence, entry.sequence &+ 1)
                if file.name != name {
                    removeFile(named: file.name)
                    save(entry)
                }
                loadedCount += 1
            case .newerVersion(let version):
                log?.notice("Kept a saved item of version \(version), newer than this outbox reads")
            case .unreadable(let error):
                log?.warning("Removed a saved item that can't be read: \(error)")
                removeFile(named: file.name)
            }
        }
        destinationsCancelledBeforeLoading = []
        log?.info("Loaded \(loadedCount) saved items")
    }

    // MARK: Testing

    /// Runs what's due now and waits for every send it starts, until nothing more is due: for tests that move a clock
    /// and then check what the outbox did. Never call it while a transport holds a send back.
    func settle() async {
        while true {
            step()
            let running = Array(sendTasks.values)
            guard !running.isEmpty else { return }
            for task in running {
                await task.value
            }
        }
    }
}

extension DeliveryState {
    /// The state's name, for logs.
    var logName: String {
        switch self {
        case .queued: "queued"
        case .sending: "sending"
        case .accepted: "accepted"
        case .failed(.expired): "failed (expired)"
        case .failed(.refused): "failed (refused)"
        case .failed(.evicted): "failed (evicted)"
        case .delivered: "delivered"
        case .read: "read"
        }
    }
}
