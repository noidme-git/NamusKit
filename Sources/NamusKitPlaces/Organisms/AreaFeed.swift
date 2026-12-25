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
    /// The work the feed runs on its own.
    enum Work: Hashable, Sendable {
        /// Reading the service's stream of updates.
        case read
        /// Waiting to read again, after a read ended or failed.
        case resubscribe
        /// Waiting for the next post to expire.
        case expiry
    }

    /// Where the posts come from.
    let service: any AreaPostService<Body>
    /// How far ahead a post may be dated, and how many posts the feed keeps.
    let policy: AreaFeedState<Body>.Policy
    /// Whether the app leaves a post out.
    let excluding: @Sendable (AreaPost<Body>) -> Bool
    /// The waits before reading again.
    let backoff: Backoff
    /// A random number from 0 up to 1 for each wait's jitter.
    let randomUnit: @Sendable () -> Double
    /// The clock the feed waits on.
    let stopwatch: Stopwatch
    /// The date posts arrive at, and expire by.
    let now: @Sendable () -> Date
    /// Where the feed writes what it does, under "places.area-feed".
    let log: Log
    /// The snapshot now, and a stream of its changes for each reader.
    nonisolated let broadcast = StateBroadcast(Snapshot())
    /// The read, and the timers.
    let tasks = OwnedTasks<Work>()

    /// The cells read.
    var cover: AreaCover
    /// Which posts are read.
    var query: AreaPostQuery
    /// The posts kept.
    var state: AreaFeedState<Body>
    /// How the read is going.
    var phase = Snapshot.Phase.loading
    /// Whether older posts may be loaded.
    var hasOlder = true
    /// Whether the app has started the feed and not stopped it.
    var isStarted = false
    /// How many reads in a row have ended or failed without holding live for the backoff's longest wait: the backoff's
    /// count.
    var failures = 0
    /// When the read running now went live, by the stopwatch; nil until it does, and once its end has been counted.
    var liveSince: Duration?
    /// When the wait to read again ends, by the stopwatch: set as each wait begins, and meaningful while it runs
    /// (`isWaitingToReadAgain`).
    var readAgainDeadline = Duration.zero
    /// The expiration date the expiry timer waits for, while it runs.
    var expiryDate: Date?
    /// Where the next page of older posts starts; nil for the newest page.
    var olderCursor: AreaPost<Body>.Page.Cursor?
    /// Whether a page of older posts is on its way.
    var isLoadingOlder = false
    /// How many times the feed has moved, so a page asked for before a move is dropped.
    var moveCount = 0

    /// Creates a feed. It reads nothing until ``start()``.
    ///
    /// - Parameters:
    ///   - service: Where the posts come from.
    ///   - cover: The cells to read.
    ///   - query: Which posts to read; every post in the cover by default.
    ///   - policy: How far ahead a post may be dated, and how many posts to keep; by default the newest 1,000, dated
    ///     up to 15 minutes ahead.
    ///   - excluding: Whether to leave a post out, such as one by a person the app hides; none by default. The feed
    ///     asks it as each post comes, so when what it leaves out changes, the app calls ``move(to:query:)`` with the
    ///     same cover to read the area again without those posts.
    ///   - backoff: The waits before reading again after a read ends or fails: by default from 1 second up to 30, each
    ///     up to half shorter at random. They grow with each read in a row that ends before it has held live for the
    ///     backoff's longest wait, each read counted once however it ends, so a backend that ends every read soon
    ///     after its stored posts is read again at the backoff's pace. A backend's own wait, when it asks for a longer
    ///     one, is kept up to the backoff's longest.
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
        backoff: Backoff = AreaFeed.defaultBackoff,
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        self.init(
            service: service,
            cover: cover,
            query: query,
            policy: policy,
            excluding: excluding,
            backoff: backoff,
            clock: clock,
            now: now,
            randomUnit: { Double.random(in: 0..<1) },
            log: log
        )
    }

    /// Creates a feed whose waits take their jitter from `randomUnit`, for tests; the defaults are the public
    /// initialiser's alone.
    init(
        service: some AreaPostService<Body>,
        cover: AreaCover,
        query: AreaPostQuery,
        policy: AreaFeedState<Body>.Policy,
        excluding: @escaping @Sendable (AreaPost<Body>) -> Bool,
        backoff: Backoff,
        clock: some Clock<Duration>,
        now: @escaping @Sendable () -> Date,
        randomUnit: @escaping @Sendable () -> Double,
        log: Log
    ) {
        self.service = service
        self.cover = cover
        self.query = query
        self.policy = policy
        self.excluding = excluding
        self.backoff = backoff
        self.randomUnit = randomUnit
        stopwatch = Stopwatch(clock)
        self.now = now
        var log = log
        log.category = "places.area-feed"
        self.log = log
        state = AreaFeedState(policy: policy)
    }

    /// The waits before reading again when the app gives none: from 1 second up to 30, each up to half shorter at
    /// random.
    @usableFromInline static var defaultBackoff: Backoff {
        Backoff(initialDelay: .seconds(1), maximumDelay: .seconds(30))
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
    ///   next call asks for the same page again, but for ``AreaPostError/unsupported`` and ``AreaPostError/malformed``:
    ///   asking again would fail the same way, so from then on the snapshot has no older posts, until a move.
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
            if Self.isFinal(error) {
                hasOlder = false
                log.error("Couldn't load older posts: \(error), for good")
                publish()
            } else {
                log.warning("Couldn't load older posts: \(error)")
            }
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
}
