import Foundation
import NamusKitCore
import Synchronization

/// An area's posts kept in memory, for tests and previews: a backend for one person, which keeps the contract every
/// ``AreaPostService`` keeps.
///
/// ```swift
/// let service = InMemoryAreaPostService<Notice>(author: me, posts: [nearby], now: { clock.date })
/// let publication = try await service.publish(draft, key: AreaPost<Notice>.WriteKey())
/// #expect(await service.posts.count == 2)
/// ```
///
/// It behaves like this:
///
/// - **Stored posts** are kept in an ``AreaFeedState`` with no capacity, so it keeps every post and follows the
///   state's rules on versions, withdrawals and dates. It dates its own posts and withdrawals by `now`, so move `now`
///   on between two writes at one address: of two versions dated alike, the one with the lower ID stays, and a
///   withdrawal covers what's dated at its moment, as on relays.
/// - **Publishing** makes a post by its author, named `post-1`, `post-2` and so on, dated now. A replaceable post's
///   address is made once for its key, `address-1`, `address-2` and so on.
/// - **Pages** run newest first, `pageSize` posts at most, and a page's cursor holds the place of its last post: the
///   next page starts after that place, so a post that comes or goes in between neither repeats one nor skips one.
///   A cursor it didn't give is ``AreaPostError/malformed``.
/// - **Write keys.** It keeps the answer of each publish and each withdrawal under its key, and gives it again to a
///   publish or a withdrawal that repeats the key, whatever that one names, changing nothing. A write that fails
///   keeps nothing, so it can be tried again.
///
/// To test what others do, ``receive(_:)-(AreaPost<Body>)`` their posts and their withdrawals. To test a failure,
/// ``setError(_:for:)`` a kind of call; to test slow calls, ``hold(_:)`` a kind and ``release(_:)`` it later; to test a
/// lost network, ``setReachable(_:)``; and to test a backend that reviews posts first, ``setHoldsForReview(_:)``.
public actor InMemoryAreaPostService<Body: Sendable & Hashable>: AreaPostService {
    /// Every call made to it, in order, recorded as the call arrives, before it waits or fails.
    public private(set) var requests: [Request] = []

    /// The stored posts it serves now, newest first: none expired or withdrawn.
    public var posts: [AreaPost<Body>] {
        state.posts
    }

    /// The person it publishes and withdraws as.
    private let author: PersonID
    /// The most posts a page holds.
    private let pageSize: Int
    /// The date its writes and its reads go by.
    private let now: @Sendable () -> Date
    /// The stored posts, every one.
    private var state: AreaFeedState<Body>
    /// The streams open now, which a stream's own end removes, wherever it runs.
    private let readers = Mutex(Readers())
    /// The kinds of call that wait until they're released, and the calls waiting.
    private let gate = CallGate<Request.Kind>()
    /// Each publish's answer, under its key.
    private var publications: [AreaPost<Body>.WriteKey: AreaPost<Body>.Publication] = [:]
    /// The keys of the withdrawals made.
    private var withdrawals: Set<AreaPost<Body>.WriteKey> = []
    /// The address made for each replaceable post's key.
    private var addresses: [AreaPost<Body>.Key: AreaPost<Body>.Address] = [:]
    /// How many posts it has made.
    private var madeCount = 0
    /// The error each kind of call fails with, while one is set.
    private var errors: [Request.Kind: AreaPostError] = [:]
    /// Whether a source answers.
    private var isReachable = true
    /// Whether publishing takes posts for review rather than serving them.
    private var holdsForReview = false

    /// Creates a service.
    ///
    /// - Parameters:
    ///   - author: The person it publishes and withdraws as: its signer.
    ///   - posts: The posts it holds at first, as a backend received them: by anyone, and kept by the same rules as
    ///     every other post.
    ///   - pageSize: The most posts a page holds; at least 1, and 100 by default.
    ///   - now: The date its writes and reads go by.
    public init(
        author: PersonID,
        posts: [AreaPost<Body>] = [],
        pageSize: Int = 100,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.author = author
        self.pageSize = max(1, pageSize)
        self.now = now
        var state = AreaFeedState<Body>(policy: AreaFeedState.Policy(capacity: nil))
        let date = now()
        for post in posts {
            _ = state.apply(.post(post), at: date)
        }
        self.state = state
    }

    // MARK: AreaPostService

    /// The stored posts in `cover` that match `query`, newest first unless the query leaves them out, then their end,
    /// then the posts and withdrawals that come while the stream is open. Unreachable, no stored post comes, and their
    /// end isn't complete.
    public func updates(
        in cover: AreaCover,
        matching query: AreaPostQuery
    ) async throws(AreaPostError) -> AsyncStream<AreaPost<Body>.Update> {
        try await arrive(.updates(in: cover, matching: query))
        let (stream, continuation) = AsyncStream.makeStream(of: AreaPost<Body>.Update.self)
        if query.includesStored, isReachable {
            for post in state.posts where Self.reads(post, in: cover, matching: query) {
                continuation.yield(.post(post))
            }
        }
        continuation.yield(.endOfStoredPosts(isComplete: isReachable))
        let id = readers.withLock { $0.add(Reader(cover: cover, query: query, continuation: continuation)) }
        continuation.onTermination = { [weak self] _ in
            self?.close(id)
        }
        return stream
    }

    /// The stored posts in `cover` that match `query`, newest first, after the cursor's place.
    ///
    /// - Throws: ``AreaPostError/malformed`` for a cursor it didn't give, and ``AreaPostError/unavailable`` while it's
    ///   unreachable.
    public func page(
        in cover: AreaCover,
        matching query: AreaPostQuery,
        after cursor: AreaPost<Body>.Page.Cursor?
    ) async throws(AreaPostError) -> AreaPost<Body>.Page {
        try await arrive(.page(in: cover, matching: query, after: cursor))
        guard isReachable else { throw .unavailable }
        var start: Position?
        if let cursor {
            guard let position = Position(cursor) else { throw .malformed }
            start = position
        }
        let older = state.posts.filter { post in
            Self.reads(post, in: cover, matching: query) && start.map { $0.precedes(post) } ?? true
        }
        let posts = Array(older.prefix(pageSize))
        let next = older.count > pageSize ? posts.last.flatMap { Position($0).cursor } : nil
        return AreaPost.Page(posts: posts, next: next, isComplete: true)
    }

    /// The stored posts with these IDs, and the newest version at each of these addresses.
    ///
    /// - Throws: ``AreaPostError/unavailable`` while it's unreachable.
    public func posts(_ targets: Set<AreaPost<Body>.Target>) async throws(AreaPostError) -> [AreaPost<Body>] {
        try await arrive(.posts(targets))
        guard isReachable else { throw .unavailable }
        return state.posts.filter { post in
            targets.contains(.post(post.id)) || post.address.map { targets.contains(.address($0)) } ?? false
        }
    }

    /// Publishes `draft` as its author, dated now, once for `key`: posted, or held while it holds posts for review.
    ///
    /// - Throws: ``AreaPostError/unavailable`` while it's unreachable, unless `key` has its answer.
    public func publish(
        _ draft: AreaPost<Body>.Draft,
        key: AreaPost<Body>.WriteKey
    ) async throws(AreaPostError) -> AreaPost<Body>.Publication {
        try await arrive(.publish(draft, key: key))
        if let answer = publications[key] {
            return answer
        }
        guard isReachable else { throw .unavailable }
        let post = make(draft)
        let answer: AreaPost<Body>.Publication
        if holdsForReview {
            answer = .held(post)
        } else {
            apply(post)
            answer = .posted(post)
        }
        publications[key] = answer
        return answer
    }

    /// Withdraws `targets` as its author, dated now, once for `key`.
    ///
    /// - Throws: ``AreaPostError/unavailable`` while it's unreachable, unless `key` has its answer.
    public func withdraw(
        _ targets: Set<AreaPost<Body>.Target>,
        key: AreaPost<Body>.WriteKey
    ) async throws(AreaPostError) {
        try await arrive(.withdraw(targets, key: key))
        guard !withdrawals.contains(key) else { return }
        guard isReachable else { throw .unavailable }
        apply(AreaPost.Deletion(author: author, targets: targets, date: now()))
        withdrawals.insert(key)
    }
}

// MARK: Scripting

extension InMemoryAreaPostService {
    /// Stores a post someone else published, as the backend would, and hands it to the open streams that read it: one
    /// it keeps by the rules of an ``AreaFeedState``, so not a copy, an older version or one that has expired.
    public func receive(_ post: AreaPost<Body>) {
        apply(post)
    }

    /// Applies a withdrawal someone else made, as the backend would: it removes only their own posts. It goes to
    /// every open stream.
    public func receive(_ deletion: AreaPost<Body>.Deletion) {
        apply(deletion)
    }

    /// Makes every call of `kind` fail with `error` from now on, before it does anything, or work again when `error`
    /// is nil.
    public func setError(_ error: AreaPostError?, for kind: Request.Kind) {
        errors[kind] = error
    }

    /// Makes every call of `kind` wait from now on, until ``release(_:)``. A held call is recorded as it arrives, and
    /// works out its answer once released; one whose task is cancelled while it waits fails with
    /// ``AreaPostError/unavailable``, as a request a network adapter gives up on does.
    public func hold(_ kind: Request.Kind) {
        gate.hold(kind)
    }

    /// Lets the held calls of `kind` go on, in the order they arrived, and stops holding the calls that follow.
    public func release(_ kind: Request.Kind) {
        gate.release(kind)
    }

    /// Makes it reachable or not from now on, as a backend whose network comes and goes.
    ///
    /// Unreachable, no source answers: a read that starts gets no stored posts, and an end of them that isn't
    /// complete; the open streams get nothing; and pages, ``posts(_:)``, publishing and withdrawing throw
    /// ``AreaPostError/unavailable``, except a write whose key has its answer. What others publish meanwhile is still
    /// stored. Reachable again, the open streams get what comes from then on.
    public func setReachable(_ isReachable: Bool) {
        self.isReachable = isReachable
    }

    /// Makes publishing take posts for review from now on, as a backend with a review queue does, or serve them again
    /// when `holds` is false. A post taken for review is answered ``AreaPost/Publication/held(_:)``, and served to no
    /// one.
    public func setHoldsForReview(_ holds: Bool) {
        holdsForReview = holds
    }
}

// MARK: Helpers

extension InMemoryAreaPostService {
    /// Records `request`, waits while its kind is held, and throws the error set for its kind.
    ///
    /// - Throws: ``AreaPostError/unavailable`` when the task is cancelled while the call is held, and the error set
    ///   for its kind.
    private func arrive(_ request: Request) async throws(AreaPostError) {
        requests.append(request)
        guard await gate.pass(request.kind) else { throw .unavailable }
        if let error = errors[request.kind] {
            throw error
        }
    }

    /// Forgets the stream `id` names, once it has ended.
    private nonisolated func close(_ id: Int) {
        readers.withLock { _ = $0.streams.removeValue(forKey: id) }
    }

    /// Stores `post`, and hands it to the open streams that read it, if the store keeps it.
    private func apply(_ post: AreaPost<Body>) {
        guard state.apply(.post(post), at: now()) else { return }
        handOn(.post(post)) { Self.reads(post, in: $0.cover, matching: $0.query) }
    }

    /// Applies `deletion` to the store, and hands it to every open stream.
    private func apply(_ deletion: AreaPost<Body>.Deletion) {
        _ = state.apply(.deletion(deletion), at: now())
        handOn(.deletion(deletion)) { _ in true }
    }

    /// Hands `update` to the open streams `isFor` picks, while it's reachable.
    private func handOn(_ update: AreaPost<Body>.Update, where isFor: (Reader) -> Bool) {
        guard isReachable else { return }
        for reader in readers.withLock({ Array($0.streams.values) }) where isFor(reader) {
            reader.continuation.yield(update)
        }
    }

    /// Whether a read of `cover` with `query` hands on `post`: whether it's in the cover and matches every field of
    /// the query, with any of a field's values.
    private static func reads(_ post: AreaPost<Body>, in cover: AreaCover, matching query: AreaPostQuery) -> Bool {
        cover.contains(post.scope)
            && (query.topics.isEmpty || !query.topics.isDisjoint(with: post.topics))
            && (query.labels.isEmpty || !query.labels.isDisjoint(with: post.labels))
            && (query.authors?.contains(post.author) ?? true)
            && (query.since.map { post.creationDate >= $0 } ?? true)
    }

    /// The post `draft` makes: its author's, dated now, with the next ID and, for a replaceable one, its key's
    /// address.
    private func make(_ draft: AreaPost<Body>.Draft) -> AreaPost<Body> {
        madeCount += 1
        var address: AreaPost<Body>.Address?
        if case .replaceable(let key) = draft.persistence {
            address = self.address(for: key)
        }
        return AreaPost(
            id: Self.identifier("post-\(madeCount)"),
            author: author,
            address: address,
            scope: draft.scope,
            topics: draft.topics,
            labels: draft.labels,
            creationDate: now(),
            expirationDate: draft.expirationDate,
            body: draft.body
        )
    }

    /// The address of the replaceable post `key` names, made the first time.
    private func address(for key: AreaPost<Body>.Key) -> AreaPost<Body>.Address {
        if let address = addresses[key] {
            return address
        }
        let address: AreaPost<Body>.Address = Self.identifier("address-\(addresses.count + 1)")
        addresses[key] = address
        return address
    }

    /// The identifier of text it makes itself, which is always short enough.
    private static func identifier<Identifier: RawRepresentable>(_ text: String) -> Identifier
    where Identifier.RawValue == String {
        guard let identifier = Identifier(rawValue: text) else {
            preconditionFailure("The service made an identifier its type refuses: \(text)")
        }
        return identifier
    }
}

// MARK: What it keeps

extension InMemoryAreaPostService {
    /// An open stream: what it reads, and where its updates go.
    private struct Reader: Sendable {
        let cover: AreaCover
        let query: AreaPostQuery
        let continuation: AsyncStream<AreaPost<Body>.Update>.Continuation
    }

    /// The streams open now, by the number each was given in the order they came.
    private struct Readers {
        var streams: [Int: Reader] = [:]
        var lastNumber = 0

        /// Keeps `reader` as an open stream, and returns its number.
        mutating func add(_ reader: Reader) -> Int {
            lastNumber += 1
            streams[lastNumber] = reader
            return lastNumber
        }
    }

    /// Where a post stands in the order pages run in: newest first, and of two dated alike, the lower ID first.
    private struct Position {
        let date: Date
        let id: String

        /// The position of `post`.
        init(_ post: AreaPost<Body>) {
            date = post.creationDate
            id = post.id.rawValue
        }

        /// The position a cursor it gave holds; nil for any other text.
        init?(_ cursor: AreaPost<Body>.Page.Cursor) {
            let parts = cursor.rawValue.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2, let seconds = TimeInterval(parts[0]), seconds.isFinite, !parts[1].isEmpty else {
                return nil
            }
            date = Date(timeIntervalSinceReferenceDate: seconds)
            id = String(parts[1])
        }

        /// The cursor that holds this position: the date's exact seconds, then the ID.
        var cursor: AreaPost<Body>.Page.Cursor? {
            AreaPost<Body>.Page.Cursor(rawValue: "\(date.timeIntervalSinceReferenceDate) \(id)")
        }

        /// Whether `post` comes after this position: older, or dated alike with a higher ID.
        func precedes(_ post: AreaPost<Body>) -> Bool {
            post.creationDate < date || (post.creationDate == date && post.id.rawValue > id)
        }
    }
}
