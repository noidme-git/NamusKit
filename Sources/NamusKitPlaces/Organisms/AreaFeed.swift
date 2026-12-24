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

    /// Starts reading the cover: the feed is loading until the stored posts have come, then live. Calling it while
    /// started does nothing.
    public func start() async {
        guard !isStarted else {
            log.debug("Asked to start while started: nothing to do")
            return
        }
        isStarted = true
        log.info("Started reading an area of \(cover.cells.count) cells")
        phase = .loading
        publish()
        read()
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

    // MARK: Reading

    /// Opens a read of the cover with the query, replacing the one before it, and hands its updates on.
    private func read() {
        let service = service
        let cover = cover
        let query = query
        tasks.run(.read, Task { [weak self] in
            let updates: AsyncStream<AreaPost<Body>.Update>
            do throws(AreaPostError) {
                updates = try await service.updates(in: cover, matching: query)
            } catch {
                return
            }
            for await update in updates {
                if case .ended = update {
                    break
                }
                await self?.handle(update)
            }
        })
    }

    /// Applies an update of the read running now; one that comes after that read was replaced or stopped is dropped.
    private func handle(_ update: AreaPost<Body>.Update) {
        guard !Task.isCancelled else {
            log.debug("An update came after its read ended: it's dropped")
            return
        }
        switch update {
        case .post, .deletion:
            if state.apply(update, at: now()) {
                publish()
            }
        case .endOfStoredPosts(let isComplete):
            if isComplete {
                phase = .live
                log.debug("The stored posts ended: live with \(state.posts.count) posts")
            } else {
                phase = .connecting
                log.warning("No source answered: connecting")
            }
            publish()
        case .ended:
            break
        }
    }

    /// Hands the snapshot to its readers; the broadcast drops one equal to the last.
    private func publish() {
        broadcast.publish(Snapshot(posts: state.posts, phase: phase, hasOlder: hasOlder))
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
        /// The read failed with an error.
        case unavailable(AreaPostError)
    }
}
