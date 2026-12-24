extension AreaFeed {
    /// What the feed shows now: its posts, how its read is going, and whether older posts may be loaded.
    public struct Snapshot: Sendable, Hashable {
        /// The posts to show, newest first: the latest version of each, none expired, withdrawn or excluded.
        public var posts: [AreaPost<Body>]
        /// How the read is going.
        public var phase: Phase
        /// Whether older posts may be loaded: true until a page says there are none, or a page fails for good
        /// (``AreaPostError/unsupported``, ``AreaPostError/malformed``), until a move.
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
        /// ``AreaPostError/unsupported`` or ``AreaPostError/malformed``, which would fail the same way again: to try
        /// again then, move to the cover again (``AreaFeed/move(to:query:)``), or stop the feed and start it.
        case unavailable(AreaPostError)
    }
}
