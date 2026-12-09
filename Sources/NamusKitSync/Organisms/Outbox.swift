import Foundation
import NamusKitCore

/// Holds what an app has to send, such as messages and receipts, and sends each item until it gets to its
/// destination, across one or more transports.
///
/// - **Routes.** Each item goes by the first of the outbox's ``Transport``s that can carry it now, in the order the
///   outbox was given them, and falls back to the next when one doesn't take it.
/// - **Sent once.** An item that no transport accepts is tried again after a backoff, until it expires or the
///   transports have refused it as often as the ``Policy`` allows. Once a transport accepts it, the outbox doesn't
///   send it again, except as the policy says: to back up a direct link that doesn't keep what it accepts, and once
///   more after a long wait without a delivery receipt. ``resend(to:)`` asks for another copy.
/// - **Receipts.** ``acknowledge(_:from:as:)`` moves an item to delivered or read. Receipts that repeat, come out of
///   order or come before their item change nothing they shouldn't.
/// - **States.** Every change in an item's ``DeliveryState`` comes through ``updates()``, for the screens that show
///   it.
/// - **Order.** Items to one destination go one at a time, more urgent ones first, and those of one priority first
///   sent in the order they were added. The outbox doesn't pace its sends: a transport whose server limits how fast
///   a client writes paces its own, going by the priority each item comes with.
/// - **Relaunches.** Items are saved in a `FileStore` from NamusKitCore, so a relaunch goes on where the last run left
///   off. Payloads rest in the store as they were added.
///
/// ```swift
/// let outbox = Outbox(
///     transports: [nearbyLink, server],
///     store: DiskFileStore(
///         directory: .applicationSupportDirectory.appending(path: "Outbox"),
///         protection: .completeUntilFirstUserAuthentication
///     ),
///     log: log
/// )
/// try await outbox.start()
///
/// await outbox.add(Outbox.Item(id: message.id, destination: contact.id, payload: encoded, priority: .high))
///
/// for await update in await outbox.updates() {
///     conversation.setState(update.state, ofMessage: update.id)
/// }
/// ```
///
/// Tell the outbox when things change: ``acknowledge(_:from:as:)`` when a receipt comes, and ``retry(for:)`` when a
/// transport may have come up, such as when the network returns, so that waiting items go at once. For a data wipe,
/// add the outbox's step with ``register(into:)``.
public actor Outbox {
    /// How many finished items the outbox remembers the outcome of, for receipts that repeat or come late, and
    /// receipts that come before their items.
    static let rememberedOutcomeCount = 2_048

    let transports: [any Transport]
    /// Whether each transport keeps what it accepts.
    let keepsAccepted: [Bool]
    /// Each transport's type name, for the log.
    let transportNames: [String]
    /// Whether any transport keeps what it accepts, so that an item a direct link took can fall back to it.
    let canFallBack: Bool
    /// The directory of the store the outbox keeps its items in.
    let directory: String
    let files: EntryFiles
    let policy: Policy
    let timeline: Timeline
    let now: @Sendable () -> Date
    /// A random number from 0 up to 1 for each backoff's jitter.
    let randomUnit: @Sendable () -> Double
    let log: Log

    /// The items the outbox holds.
    var entries: [Key: Entry] = [:]
    /// The items that left the outbox lately, delivered, read or failed, and those receipts named before they came.
    var recentKeys = RecentKeys<Key>(capacity: Outbox.rememberedOutcomeCount)
    /// The state each of ``recentKeys`` ended in.
    var recentStates: [Key: DeliveryState] = [:]
    /// When each rate-limited transport may be sent to again, by its index.
    var pausedUntil: [Int: Duration] = [:]
    /// The send under way to each destination, by its ID. A destination stays busy until its transport returns, even
    /// when the send's item has left the outbox.
    var inFlight: [String: UInt64] = [:]
    /// The sends under way, by their IDs.
    var sendTasks: [UInt64: Task<Void, Never>] = [:]
    var lastSendID: UInt64 = 0
    var nextSequence: UInt64 = 0
    var isRunning = false
    /// Whether the items an earlier run saved have been loaded, or erased, so that none is to be loaded in this run.
    var isLoaded = false
    /// What the app asked of saved items before they were loaded, for the load to honour.
    var requestsBeforeLoading = RequestsBeforeLoading()
    var timer: Task<Void, Never>?
    var timerMark: Duration?
    var subscribers: [UInt64: AsyncStream<Update>.Continuation] = [:]
    var lastSubscriberID: UInt64 = 0

    /// Creates an outbox. It sends nothing until ``start()``.
    ///
    /// - Parameters:
    ///   - transports: The ways items can go, in the order they're tried: each item goes by the first that can carry
    ///     it, and falls back to the next.
    ///   - store: Where items are saved, so a relaunch goes on with them. Payloads rest in it as they were added, so
    ///     protect its files (on iOS, at least until the first unlock, which lets the outbox work in the background),
    ///     and keep them out of backups.
    ///   - directory: The directory of `store` the outbox keeps its items in; one of its own.
    ///   - policy: When items are sent again, and when the outbox gives up on them.
    ///   - clock: The clock that times backoffs, send time limits and deadlines.
    ///   - now: The date saved with each item, which its lifetime and its redelivery run from, so they outlast a
    ///     relaunch.
    ///   - log: Where the outbox writes what happens to items, under the category "sync", with their IDs and
    ///     destinations redacted.
    public init(
        transports: [any Transport],
        store: some FileStore,
        directory: String = "outbox",
        policy: Policy = .standard,
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        self.init(
            transports: transports,
            store: store,
            directory: directory,
            policy: policy,
            clock: clock,
            now: now,
            randomUnit: { Double.random(in: 0..<1) },
            log: log
        )
    }

    /// Creates an outbox whose backoff jitter comes from `randomUnit`, for tests.
    init(
        transports: [any Transport],
        store: some FileStore,
        directory: String = "outbox",
        policy: Policy,
        clock: some Clock<Duration>,
        now: @escaping @Sendable () -> Date,
        randomUnit: @escaping @Sendable () -> Double,
        log: Log
    ) {
        precondition(!directory.isEmpty, "An outbox keeps its items in a directory of its own.")
        self.transports = transports
        keepsAccepted = transports.map { $0.keepsAcceptedItems }
        transportNames = transports.map { String(describing: type(of: $0)) }
        canFallBack = transports.contains { $0.keepsAcceptedItems }
        self.directory = directory
        files = EntryFiles(store: store, directory: directory)
        self.policy = policy
        timeline = Timeline(clock)
        self.now = now
        self.randomUnit = randomUnit
        var log = log
        log.category = "sync"
        self.log = log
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
    /// store whose files are protected until then. What the app did before it is kept: an item added again goes on
    /// from where the last run left it, and cancellations, receipts and requests to send again apply to the saved
    /// items too. Calling it while the outbox runs does nothing.
    ///
    /// - Throws: The store's error when the saved items can't be read, such as `CoreError.deviceLocked` while the device is
    ///   locked. The outbox doesn't start; call this again later.
    public func start() throws {
        guard !isRunning else {
            log.debug("Asked to start while running: nothing to do")
            return
        }
        if !isLoaded {
            do {
                try loadSavedEntries()
            } catch {
                log.error("Couldn't start: the saved items can't be read: \(error)")
                throw error
            }
            isLoaded = true
        }
        isRunning = true
        log.info("Started, holding \(entries.count) items")
        step()
    }

    /// Stops sending. Sends under way finish, and what they report is kept; nothing else goes until ``start()``.
    ///
    /// Items can still be added, cancelled and acknowledged while the outbox is stopped.
    public func stop() {
        isRunning = false
        schedule(at: nil)
        log.info("Stopped, holding \(entries.count) items")
    }

    // MARK: Items

    /// Adds an item, which goes as soon as a transport can carry it.
    ///
    /// An item the outbox holds already, by its ID and destination, is left as it is, so an item is sent once
    /// however often it's added, before ``start()`` and across relaunches too. One whose delivery or read receipt came
    /// first is reported delivered or read at once and never sent. One that failed is sent afresh: it starts over at
    /// ``DeliveryState/queued``.
    ///
    /// When the outbox already holds the policy's most items waiting for the destination, the least urgent of them
    /// and this one, the oldest first, is pushed out and fails as evicted.
    public func add(_ item: Item) {
        let key = Key(item)
        guard entries[key] == nil else {
            log.debug("Already holds \(redacted: item.id) for \(redacted: item.destination): left as it is")
            return
        }
        if let state = recentStates[key], state >= .delivered {
            log.debug("""
                \(redacted: item.id) for \(redacted: item.destination) is \(public: state.logName) already: not \
                sending it
                """)
            publish(Update(id: item.id, destination: item.destination, state: state))
            return
        }
        if !isLoaded, let saved = savedEntryBeforeLoading(key) {
            // Saved by an earlier run: it goes on from there.
            entries[key] = saved
            log.debug("""
                \(redacted: item.id) for \(redacted: item.destination) goes on from where an earlier run left it, \
                \(public: saved.state.logName)
                """)
            publish(update(key, saved.state))
            return
        }
        let entry = Entry(item: item, sequence: nextSequence, addedAt: now())
        nextSequence &+= 1
        entries[key] = entry
        if !isLoaded {
            requestsBeforeLoading.addedKeys.insert(key)
        }
        if isLoaded || !requestsBeforeLoading.unreadKeys.contains(key) {
            save(entry)
        }
        log.info("""
            Added \(redacted: item.id) for \(redacted: item.destination), \(public: item.priority.logName) priority
            """)
        publish(update(key, .queued))
        makeRoom(for: item.destination)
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
        if !isLoaded {
            requestsBeforeLoading.cancelledKeys.insert(key)
        }
        guard entries[key] != nil else {
            if !isLoaded {
                removeFile(key)
            }
            log.debug("Doesn't hold \(redacted: id) for \(redacted: destination): nothing to cancel")
            return
        }
        forget(key)
        log.info("Cancelled \(redacted: id) for \(redacted: destination)")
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
            requestsBeforeLoading.cancelledDestinations.insert(destination)
        }
        log.info("Cancelled \(keys.count) items for \(redacted: destination)")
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
                log.debug("""
                    A \(public: state.logName) receipt for \(redacted: id) from \(redacted: destination) changes \
                    nothing: it's \(public: previous.logName) already
                    """)
                return
            }
            if !isLoaded {
                removeFile(key)
            }
        }
        remember(state, for: key)
        log.info("\(redacted: id) for \(redacted: destination) is \(public: state.logName)")
        publish(update(key, state))
        step()
    }

    /// Tries at once the items that wait for a transport, without waiting out their backoff.
    ///
    /// Call it when a transport may have come up, such as when the network comes back or a device connects. An item
    /// a transport refused still waits out its backoff, so that retrying often doesn't use up its attempts. Items a
    /// transport accepted aren't sent again; see ``resend(to:)``.
    ///
    /// - Parameter destination: The destination whose items to try, or nil, the default, for every destination.
    public func retry(for destination: String? = nil) {
        var count = 0
        for (key, entry) in entries where destination.map({ $0 == key.destination }) ?? true {
            guard !entry.isBackingOffAfterRefusal, entry.retryMark != nil || entry.missedTries > 0 else { continue }
            entries[key]?.retryMark = nil
            entries[key]?.missedTries = 0
            count += 1
        }
        if let destination {
            log.info("Trying \(count) waiting items for \(redacted: destination) at once")
        } else {
            log.info("Trying \(count) waiting items at once")
        }
        step()
    }

    /// Sends every undelivered item for `destination` once more, those a transport accepted included.
    ///
    /// Use it when copies already accepted may not get there, or a better way to the destination came up: its keys
    /// changed, so what was sealed to the old ones can't be opened, or a direct link to it connected, which delivers
    /// before it fetches from a server. Items not yet accepted are tried at once, and one whose send is under way
    /// goes once more after it. The copies go through the transports in their usual order.
    public func resend(to destination: String) {
        if !isLoaded {
            requestsBeforeLoading.resentDestinations.insert(destination)
        }
        for key in entries.keys where key.destination == destination {
            guard var entry = entries[key] else { continue }
            let changed = entry.requestResend()
            entries[key] = entry
            if changed {
                save(entry)
            }
        }
        log.info("Sending again what's undelivered for \(redacted: destination)")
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
    /// Each update carries the item's state now, so show the latest: an item added again after it failed starts
    /// over. Each call makes a stream of its own, so several screens can follow the outbox at once. A stream ends
    /// when the task iterating it is cancelled, or when the outbox is released.
    public func updates() -> AsyncStream<Update> {
        let (stream, continuation) = AsyncStream.makeStream(of: Update.self)
        lastSubscriberID &+= 1
        let id = lastSubscriberID
        subscribers[id] = continuation
        log.debug("A reader follows the updates: \(subscribers.count) in all")
        continuation.onTermination = { [weak self] _ in
            guard let self else { return }
            Task { await self.unsubscribe(id) }
        }
        return stream
    }

    /// Erases every item, saved or not, and the outcomes the outbox remembers, as for a data wipe. Sends under way
    /// are cancelled, and no update reports the items.
    ///
    /// - Throws: The store's error when the saved items can't be removed. The items are gone from memory either way,
    ///   and the saved ones aren't loaded in this run; call this again to remove them.
    public func removeAll() throws {
        for task in sendTasks.values {
            task.cancel()
        }
        entries = [:]
        recentKeys.removeAll()
        recentStates = [:]
        requestsBeforeLoading = RequestsBeforeLoading()
        isLoaded = true
        defer { step() }
        do {
            try files.removeAll()
        } catch {
            log.error("Couldn't remove the saved items: \(error)")
            throw error
        }
        log.notice("Removed every item")
    }

    /// Adds the outbox's step to a data wipe: in the wipe's ``DataWipe/Phase/stop`` phase, since it stops sends as it
    /// erases the items.
    ///
    /// - Parameter registry: The registry the app builds its data wipe from.
    public nonisolated func register(into registry: inout Registry) {
        registry.add(DataWipe.Step("outbox:\(directory)", phase: .stop) { try await self.removeAll() })
        log.debug("Added the step that removes every item to the registry")
    }
}
