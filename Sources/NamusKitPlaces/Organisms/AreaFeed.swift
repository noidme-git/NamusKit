import Foundation
import NamusKitCore

/// The live feed of an area: the posts in a cover that match a query, as they come, kept by an ``AreaFeedState``, and
/// how the read is going, as one ``Snapshot`` to show.
///
/// ```swift
/// let feed = AreaFeed(service: service, cover: AreaCover(cells: [here] + here.neighbors), log: log)
/// await feed.start()
/// for await snapshot in feed.snapshots() {
///     show(snapshot.posts, connecting: snapshot.phase == .connecting)
/// }
/// ```
///
/// It reads through any ``AreaPostService``, so the same feed shows a channel's messages, notes left for a
/// neighbourhood or listings, whatever backend carries them.
public actor AreaFeed<Body: Sendable & Hashable> {
    /// What the feed shows now: its posts, how its read is going, and whether older posts may be loaded.
    public struct Snapshot: Sendable, Hashable {
        /// The posts to show, newest first: the latest version of each, none expired, withdrawn or excluded.
        public var posts: [AreaPost<Body>]
        /// How the read is going.
        public var phase: Phase
        /// Whether older posts may be loaded: true until a page says there are none.
        public var hasOlder: Bool

        /// Creates a snapshot, such as one for a preview of the view that shows a feed.
        ///
        /// - Parameters:
        ///   - posts: The posts to show, newest first; none by default.
        ///   - phase: How the read is going; loading by default.
        ///   - hasOlder: Whether older posts may be loaded; true by default.
        public init(posts: [AreaPost<Body>] = [], phase: Phase = .loading, hasOlder: Bool = true) {
            self.posts = posts
            self.phase = phase
            self.hasOlder = hasOlder
        }
    }

    /// The work the feed runs on its own.
    private enum Work: Hashable, Sendable {
        /// Reading the service's stream of updates.
        case read
        /// Waiting to read again, after a read ended or failed.
        case resubscribe
        /// Waiting for the next post to expire.
        case expiry
    }

    /// Where the posts come from.
    private let service: any AreaPostService<Body>
    /// How far ahead a post may be dated, and how many posts the feed keeps.
    private let policy: AreaFeedState<Body>.Policy
    /// Whether the app leaves a post out.
    private let excluding: @Sendable (AreaPost<Body>) -> Bool
    /// The waits before reading again.
    private let backoff: Backoff
    /// The clock the feed waits on.
    private let stopwatch: Stopwatch
    /// The date posts arrive at, and expire by.
    private let now: @Sendable () -> Date
    /// Where the feed writes what it does, under "places.area-feed".
    private let log: Log
    /// The snapshot now, and a stream of its changes for each reader.
    private nonisolated let broadcast = StateBroadcast(Snapshot())
    /// The read, and the timers.
    private let tasks = OwnedTasks<Work>()

    /// The cells read.
    private var cover: AreaCover
    /// Which posts are read.
    private var query: AreaPostQuery
    /// The posts kept.
    private var state: AreaFeedState<Body>
    /// How the read is going.
    private var phase = Snapshot.Phase.loading
    /// Whether older posts may be loaded.
    private var hasOlder = true
    /// Whether the app has started the feed and not stopped it.
    private var isStarted = false
    /// How many reads in a row have ended or failed before their stored posts all came: the backoff's count.
    private var failures = 0
    /// The expiration date the expiry timer waits for, while it runs.
    private var expiryDate: Date?
    /// Where the next page of older posts starts; nil for the newest page.
    private var olderCursor: AreaPost<Body>.Page.Cursor?
    /// Whether a page of older posts is on its way.
    private var isLoadingOlder = false
    /// How many times the feed has moved, so a page asked for before a move is dropped.
    private var moveCount = 0

    /// Creates a feed. It reads nothing until ``start()``.
    ///
    /// - Parameters:
    ///   - service: Where the posts come from.
    ///   - cover: The cells to read.
    ///   - query: Which posts to read; every post in the cover by default.
    ///   - policy: How far ahead a post may be dated, and how many posts to keep; by default the newest 1,000, dated
    ///     up to 15 minutes ahead.
    ///   - excluding: Whether to leave a post out, such as one by a person the app hides; none by default.
    ///   - backoff: The waits before reading again after a read ends or fails: from 1 second up to 30 by default.
    ///   - clock: The clock the feed waits on, to read again and to remove posts as they expire.
    ///   - now: The date posts arrive at, and expire by.
    ///   - log: Where to write what the feed does, under "places.area-feed": its phases and counts, never a post's
    ///     body, its author, its words or its cells.
    public init(
        service: some AreaPostService<Body>,
        cover: AreaCover,
        query: AreaPostQuery = AreaPostQuery(),
        policy: AreaFeedState<Body>.Policy = AreaFeedState<Body>.Policy(),
        excluding: @escaping @Sendable (AreaPost<Body>) -> Bool = { _ in false },
        backoff: Backoff = Backoff(initialDelay: .seconds(1), maximumDelay: .seconds(30)),
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        self.service = service
        self.cover = cover
        self.query = query
        self.policy = policy
        self.excluding = excluding
        self.backoff = backoff
        stopwatch = Stopwatch(clock)
        self.now = now
        var log = log
        log.category = "places.area-feed"
        self.log = log
        state = AreaFeedState(policy: policy)
    }

    // MARK: Running

    /// Starts reading the cover: the feed is loading until the stored posts have come, then live. The posts it
    /// kept from before it stopped stay, but for those that have expired since. Calling it while started does
    /// nothing.
    public func start() async {
        guard !isStarted else {
            log.debug("Asked to start while started: nothing to do")
            return
        }
        isStarted = true
        failures = 0
        phase = .loading
        let expired = removeExpired()
        log.info("Started reading an area of \(cover.cells.count) cells, with \(state.posts.count) posts kept")
        if expired > 0 {
            log.debug("\(expired) posts kept had expired")
        }
        publish()
        read()
    }

    /// Stops reading, and the timers with it, until ``start()``. The snapshot stays as it is, posts and phase. Calling
    /// it while stopped does nothing.
    public func stop() async {
        guard isStarted else {
            log.debug("Asked to stop while stopped: nothing to do")
            return
        }
        isStarted = false
        tasks.cancelAll()
        expiryDate = nil
        log.info("Stopped reading, with \(state.posts.count) posts kept")
    }

    /// Reads another cover, and another query when one is given, from the start: the posts of the old one go, its
    /// read and its timers end, and, while started, the feed reads the new one at once, loading.
    ///
    /// - Parameters:
    ///   - cover: The cells to read from now on.
    ///   - query: Which posts to read from now on; nil keeps the query.
    public func move(to cover: AreaCover, query: AreaPostQuery? = nil) async {
        tasks.cancelAll()
        expiryDate = nil
        self.cover = cover
        if let query {
            self.query = query
        }
        state = AreaFeedState(policy: policy)
        phase = .loading
        hasOlder = true
        olderCursor = nil
        isLoadingOlder = false
        moveCount += 1
        failures = 0
        log.info("Moved to an area of \(cover.cells.count) cells")
        publish()
        if isStarted {
            read()
        }
    }

    /// Loads the next page of older posts, and adds them after those shown, until a page says there are no more.
    ///
    /// The first page is the newest, so its posts may already show; each after it starts where the last ended. With
    /// no older posts left, or while a page is on its way, it asks for nothing, and the posts come with the page on
    /// its way. A page asked for before ``move(to:query:)`` is dropped when it comes.
    ///
    /// - Throws: The service's ``AreaPostError`` when no page could be read. The snapshot stays as it was, and the
    ///   next call asks for the same page again.
    public func loadOlder() async throws(AreaPostError) {
        guard hasOlder else {
            log.debug("Asked for older posts with none left: nothing to do")
            return
        }
        guard !isLoadingOlder else {
            log.debug("Asked for older posts with a page on its way: nothing to do")
            return
        }
        isLoadingOlder = true
        let moves = moveCount
        log.info("Loading older posts")
        let page: AreaPost<Body>.Page
        do throws(AreaPostError) {
            page = try await service.page(in: cover, matching: query, after: olderCursor)
        } catch {
            guard moves == moveCount else { return }
            isLoadingOlder = false
            log.warning("Couldn't load older posts: \(error)")
            throw error
        }
        guard moves == moveCount else {
            log.debug("A page of older posts came for the area before a move: it's dropped")
            return
        }
        isLoadingOlder = false
        olderCursor = page.next
        hasOlder = page.next != nil
        let date = now()
        var added = 0
        for post in page.posts where !excludes(post) {
            if state.apply(.post(post), at: date) {
                added += 1
            }
        }
        log.debug("A page of \(page.posts.count) older posts added \(added); more to load: \(hasOlder)")
        publish()
    }

    // MARK: The snapshot

    /// What the feed shows now.
    public nonisolated var snapshot: Snapshot {
        broadcast.state
    }

    /// A stream of the snapshot now and each change after it, never the same snapshot twice in a row, until the
    /// reader stops or the feed is released.
    public nonisolated func snapshots() -> AsyncStream<Snapshot> {
        broadcast.makeStream()
    }

    /// Whether the feed waits to read again by itself; false once a read has failed for good. For tests.
    var isWaitingToReadAgain: Bool {
        tasks.task(for: .resubscribe) != nil
    }

    // MARK: Reading

    /// Opens a read of the cover with the query, replacing the one before it, and hands its updates on.
    private func read() {
        tasks.cancel(.resubscribe)
        let service = service
        let cover = cover
        let query = query
        tasks.run(.read, Task { [weak self] in
            let updates: AsyncStream<AreaPost<Body>.Update>
            do throws(AreaPostError) {
                updates = try await service.updates(in: cover, matching: query)
            } catch {
                await self?.readFailed(error)
                return
            }
            var ending: AreaPostError?
            for await update in updates {
                if case .ended(let error) = update {
                    ending = error
                    break
                }
                await self?.handle(update)
            }
            await self?.readEnded(ending)
        })
    }

    /// Applies an update of the read running now; one that comes after that read was replaced or stopped is dropped.
    private func handle(_ update: AreaPost<Body>.Update) {
        guard !Task.isCancelled else {
            log.debug("An update came after its read ended: it's dropped")
            return
        }
        switch update {
        case .post(let post) where excludes(post):
            break
        case .post, .deletion:
            if state.apply(update, at: now()) {
                publish()
            }
        case .endOfStoredPosts(isComplete: true):
            phase = .live
            failures = 0
            log.debug("The stored posts ended: live with \(state.posts.count) posts")
            publish()
        case .endOfStoredPosts(isComplete: false):
            phase = .connecting
            let wait = readAgain(after: nil)
            log.warning("No source answered: connecting, and reading again in \(wait)")
            publish()
        case .ended:
            break
        }
    }

    /// Goes on from the end of the read running now: with no error, it connects again after a wait; with one, the
    /// read has failed.
    private func readEnded(_ error: AreaPostError?) {
        guard !Task.isCancelled else { return }
        if let error {
            readFailed(error)
            return
        }
        phase = .connecting
        let wait = readAgain(after: nil)
        log.warning("The read ended: connecting, and reading again in \(wait)")
        publish()
    }

    /// Shows that the read running now failed, and reads again after a wait unless it failed for good: the backend
    /// doesn't do it, or answered in a way that can't be read, and trying again would fail the same way.
    private func readFailed(_ error: AreaPostError) {
        guard !Task.isCancelled else { return }
        phase = .unavailable(error)
        switch error {
        case .unsupported, .malformed:
            log.error("Couldn't read: \(error), for good")
        default:
            let wait = readAgain(after: error)
            log.warning("Couldn't read: \(error); reading again in \(wait)")
        }
        publish()
    }

    /// Reads again once a wait has passed, which grows with each failure in a row and is at least what a backend
    /// asked for.
    ///
    /// - Returns: The wait.
    private func readAgain(after error: AreaPostError?) -> Duration {
        failures += 1
        var wait = backoff.delay(afterFailures: failures, randomUnit: Double.random(in: 0..<1))
        if case .rateLimited(let retryAfter?) = error {
            wait = max(wait, retryAfter)
        }
        let deadline = stopwatch.elapsed + wait
        let stopwatch = stopwatch
        tasks.run(.resubscribe, Task { [weak self] in
            do {
                try await stopwatch.sleep(until: deadline)
            } catch {
                return
            }
            await self?.resubscribe()
        })
        return wait
    }

    /// Reads again, once the wait has passed, unless the timer was replaced or cancelled meanwhile.
    private func resubscribe() {
        guard !Task.isCancelled else { return }
        tasks.finish(.resubscribe)
        log.debug("Reading again")
        read()
    }

    /// Whether the app leaves `post` out.
    private func excludes(_ post: AreaPost<Body>) -> Bool {
        guard excluding(post) else { return false }
        log.debug("Left out a post the app excludes")
        return true
    }

    // MARK: Expiry

    /// Removes the posts expired by now.
    ///
    /// - Returns: How many posts it removed.
    private func removeExpired() -> Int {
        let count = state.posts.count
        guard state.advance(to: now()) else { return 0 }
        return count - state.posts.count
    }

    /// While started, waits on the clock until the first post there expires, unless the timer already waits for that
    /// date; with none to expire, ends the timer.
    private func watchExpiry() {
        guard isStarted, let next = state.nextExpirationDate else {
            tasks.cancel(.expiry)
            expiryDate = nil
            return
        }
        guard next != expiryDate else { return }
        expiryDate = next
        let deadline = stopwatch.elapsed + .seconds(next.timeIntervalSince(now()))
        let stopwatch = stopwatch
        tasks.run(.expiry, Task { [weak self] in
            do {
                try await stopwatch.sleep(until: deadline)
            } catch {
                return
            }
            await self?.expiryDue()
        })
    }

    /// Removes the posts expired by now, once the timer's date has come, and waits for the next.
    private func expiryDue() {
        guard !Task.isCancelled else { return }
        tasks.finish(.expiry)
        expiryDate = nil
        let expired = removeExpired()
        log.debug("\(expired) posts expired")
        publish()
    }

    // MARK: Publishing

    /// Hands the snapshot to its readers, where the broadcast drops one equal to the last, and waits for the next post
    /// to expire.
    private func publish() {
        broadcast.publish(Snapshot(posts: state.posts, phase: phase, hasOlder: hasOlder))
        watchExpiry()
    }
}

extension AreaFeed.Snapshot {
    /// How a feed's read is going. Posts stay as they are from one phase to the next, so nothing shows empty while
    /// the feed connects again.
    public enum Phase: Sendable, Hashable {
        /// The read has started and its stored posts are coming.
        case loading
        /// The stored posts have all come, and new ones come as they're published.
        case live
        /// No source answers now: the feed reads again after a wait. Show the posts as they are, not the area as
        /// empty.
        case connecting
        /// The read failed with an error. The feed reads again after a wait, unless the error is
        /// ``AreaPostError/unsupported`` or ``AreaPostError/malformed``, which would fail the same way again.
        case unavailable(AreaPostError)
    }
}
