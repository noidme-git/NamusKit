import Foundation
import NamusKitCore
import Synchronization

/// An area's posts kept in memory: the test double and the preview source for everything built on an
/// ``AreaPostService``, such as a live feed of an area or a marketplace whose listings are area posts. It answers as
/// a backend for one person would, keeping the contract every service keeps, so code tested on it meets the same
/// rules over a real backend.
///
/// ```swift
/// @Test func aPublishedNoticeIsServed() async throws {
///     let clock = ManualClock()
///     let service = InMemoryAreaPostService<Notice>(author: me, posts: [nearby], now: { clock.date })
///     let publication = try await service.publish(draft, key: AreaPost<Notice>.WriteKey())
///     #expect(await service.posts.count == 2)
/// }
/// ```
///
/// For a preview, give it the posts to show: it serves them by the same rules, newest first.
///
/// It behaves like this:
///
/// - **Stored posts** are kept in an ``AreaFeedState`` with no capacity, so it keeps every post and follows the
///   state's rules on versions, withdrawals and dates. It dates its own posts and withdrawals by `now`, and its writes
///   at one address in the order it makes them, as the contract says: a new version after the address's last version
///   and withdrawal, a second on when `now` hasn't moved that far, and a withdrawal no earlier than the last version.
///   So each takes effect however soon it follows the one before, though of two versions dated alike the one with the
///   lower ID stays, and a withdrawal covers what's dated up to it, as on relays.
/// - **Publishing** makes a post by its author, named `post-1`, `post-2` and so on, dated now, or a replaceable post's
///   new version after its address's last write. A replaceable post's address is made once for its key, `address-1`,
///   `address-2` and so on. A name a post it was given or received
///   has is skipped, so its own posts never stand for another's. An ephemeral post goes only to the streams open
///   then, and withdrawing it is ``AreaPostError/unsupported``.
/// - **Pages** run newest first, `pageSize` posts at most, and a page's cursor holds the place of its last post: the
///   next page starts after that place, so a post that comes or goes in between neither repeats one nor skips one.
///   A cursor it didn't give is ``AreaPostError/malformed``.
/// - **Write keys.** It keeps the answer of each publish and each withdrawal under its key, and gives it again to a
///   publish or a withdrawal that repeats the key, whatever that one names, changing nothing, even while it's
///   unreachable or set to fail. A write that fails keeps nothing, so it can be tried again; a withdrawal that throws
///   ``AreaPostError/copiesPending`` keeps only its moment, as it's made.
///
/// To test what others do, `receive(_:)` their posts and their withdrawals. To test a failure, ``setError(_:for:)`` a
/// kind of call; to test slow calls, ``hold(_:)`` a kind and ``release(_:)`` it later; to test a lost network,
/// ``setReachable(_:)``; to test a backend that reviews posts first, ``setHoldsForReview(_:)``; and to test a stream
/// that ends, ``endStreams(with:)``. ``requests`` holds every call it was asked, and ``watcherCount`` the streams
/// still open.
///
/// As a stand-in for tests and previews, it never logs.
public actor InMemoryAreaPostService<Body: Sendable & Hashable>: AreaPostService {
    /// Every call made to it, in order, recorded as the call arrives, before it waits or fails.
    public private(set) var requests: [Request] = []

    /// The stored posts it serves now, newest first: none expired or withdrawn.
    public var posts: [AreaPost<Body>] {
        served()
    }

    /// How many streams are open: reads that haven't ended, and whose consumer hasn't stopped reading.
    public nonisolated var watcherCount: Int {
        readers.withLock { $0.streams.count }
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
    let readers = Mutex(Readers())
    /// The kinds of call that wait until they're released, and the calls waiting.
    let gate = CallGate<Request.Kind>()
    /// Each publish's answer, under its key.
    private var publications: [AreaPost<Body>.WriteKey: AreaPost<Body>.Publication] = [:]
    /// The keys of the withdrawals made.
    private var withdrawals: Set<AreaPost<Body>.WriteKey> = []
    /// The moment of each withdrawal made while copies elsewhere were still to take it, under its key.
    private var pendingWithdrawals: [AreaPost<Body>.WriteKey: Date] = [:]
    /// The address made for each replaceable post's key.
    private var addresses: [AreaPost<Body>.Key: AreaPost<Body>.Address] = [:]
    /// The date of its last write at each of its addresses, which dates the next one there.
    private var dates = VersionDates<AreaPost<Body>.Address>()
    /// The names it gives its own posts and addresses.
    var names: Names
    /// The IDs of the ephemeral posts it published, which were never stored.
    private var ephemeralIDs: Set<AreaPost<Body>.ID> = []
    /// The error each kind of call fails with, while one is set.
    var errors: [Request.Kind: AreaPostError] = [:]
    /// Whether a source answers.
    var isReachable = true
    /// Whether publishing takes posts for review rather than serving them.
    var holdsForReview = false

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
        var names = Names()
        let date = now()
        for post in posts {
            _ = state.apply(.post(post), at: date)
            names.take(post)
        }
        self.state = state
        self.names = names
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
            for post in served() where Self.reads(post, in: cover, matching: query) {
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
        let older = served().filter { post in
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
        return served().filter { post in
            targets.contains(.post(post.id)) || post.address.map { targets.contains(.address($0)) } ?? false
        }
    }

    /// Publishes `draft` as its author, dated now, or a replaceable post's new version after its address's last write,
    /// once for `key`: posted, or held while it holds posts for review. An ephemeral post goes only to the open streams
    /// that read it, and isn't stored.
    ///
    /// - Throws: The error set for publishing, and ``AreaPostError/unavailable`` while it's unreachable, unless `key`
    ///   has its answer.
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
        let isEphemeral = draft.persistence == .ephemeral
        if isEphemeral {
            ephemeralIDs.insert(post.id)
        }
        let answer: AreaPost<Body>.Publication
        if holdsForReview {
            answer = .held(post)
        } else {
            if !isEphemeral {
                apply(post)
            } else if !post.isExpired(at: now()) {
                handOn(post)
            }
            answer = .posted(post)
        }
        publications[key] = answer
        return answer
    }

    /// Withdraws `targets` as its author, dated now, or with the last version at an address it names when that's later,
    /// once for `key`. Set to fail with ``AreaPostError/copiesPending``, it withdraws them first, as a backend whose
    /// copies elsewhere take the withdrawal only later does, and keeps no answer for `key`: sent again with it, it
    /// withdraws what it named as of the moment it first did, so a version published at an address since stays.
    ///
    /// - Throws: The error set for withdrawing, ``AreaPostError/unsupported`` when a target is an ephemeral post it
    ///   published, and ``AreaPostError/unavailable`` while it's unreachable, unless `key` has its answer.
    public func withdraw(
        _ targets: Set<AreaPost<Body>.Target>,
        key: AreaPost<Body>.WriteKey
    ) async throws(AreaPostError) {
        let isPendingElsewhere: Bool
        do throws(AreaPostError) {
            try await arrive(.withdraw(targets, key: key))
            isPendingElsewhere = false
        } catch .copiesPending {
            isPendingElsewhere = true
        }
        guard !withdrawals.contains(key) else { return }
        guard !targets.contains(where: isEphemeral) else { throw .unsupported }
        guard isReachable else { throw .unavailable }
        let date: Date
        if let pending = pendingWithdrawals[key] {
            date = pending
        } else {
            let addresses = targets.compactMap { target in
                if case .address(let address) = target { address } else { nil }
            }
            date = dates.deletion(at: addresses, madeAt: now())
        }
        apply(AreaPost.Deletion(author: author, targets: targets, date: date))
        guard !isPendingElsewhere else {
            pendingWithdrawals[key] = date
            throw .copiesPending
        }
        pendingWithdrawals[key] = nil
        withdrawals.insert(key)
    }
}

// MARK: Helpers

extension InMemoryAreaPostService {
    /// Records `request`, waits while its kind is held, and throws the error set for its kind, unless `request` is a
    /// write whose key has its answer: that one goes on to get it. Whether it has one is read once the call is let
    /// through, so a held call sees the answers made while it waited.
    ///
    /// - Throws: ``AreaPostError/unavailable`` when the task is cancelled while the call is held, and the error set
    ///   for its kind.
    private func arrive(_ request: Request) async throws(AreaPostError) {
        requests.append(request)
        guard await gate.pass(request.kind) else { throw .unavailable }
        if let error = errors[request.kind], !hasAnswer(request) {
            throw error
        }
    }

    /// Whether `request` is a write whose key has its answer: a publication, or a withdrawal done.
    private func hasAnswer(_ request: Request) -> Bool {
        switch request {
        case .publish(_, let key): publications[key] != nil
        case .withdraw(_, let key): withdrawals.contains(key)
        case .updates, .page, .posts: false
        }
    }

    /// Forgets the stream `id` names, once it has ended.
    private nonisolated func close(_ id: Int) {
        readers.withLock { _ = $0.streams.removeValue(forKey: id) }
    }

    /// The stored posts, once those expired by now are gone.
    private func served() -> [AreaPost<Body>] {
        _ = state.advance(to: now())
        return state.posts
    }

    /// Stores `post`, and hands it to the open streams that read it, if the store keeps it.
    func apply(_ post: AreaPost<Body>) {
        guard state.apply(.post(post), at: now()) else { return }
        handOn(post)
    }

    /// Hands `post` to the open streams that read it.
    private func handOn(_ post: AreaPost<Body>) {
        handOn(.post(post)) { Self.reads(post, in: $0.cover, matching: $0.query) }
    }

    /// Whether `target` names an ephemeral post it published.
    private func isEphemeral(_ target: AreaPost<Body>.Target) -> Bool {
        guard case .post(let id) = target else { return false }
        return ephemeralIDs.contains(id)
    }

    /// Applies `deletion` to the store, and hands it to every open stream.
    func apply(_ deletion: AreaPost<Body>.Deletion) {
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

    /// The post `draft` makes: its author's, with the next ID, dated now, or for a replaceable one, at its key's
    /// address and dated after the last write there.
    private func make(_ draft: AreaPost<Body>.Draft) -> AreaPost<Body> {
        var address: AreaPost<Body>.Address?
        var date = now()
        if case .replaceable(let key) = draft.persistence {
            let made = self.address(for: key)
            address = made
            date = dates.version(at: made, madeAt: date)
        }
        return AreaPost(
            id: names.nextID(),
            author: author,
            address: address,
            scope: draft.scope,
            topics: draft.topics,
            labels: draft.labels,
            creationDate: date,
            expirationDate: draft.expirationDate,
            body: draft.body
        )
    }

    /// The address of the replaceable post `key` names, made the first time.
    private func address(for key: AreaPost<Body>.Key) -> AreaPost<Body>.Address {
        if let address = addresses[key] {
            return address
        }
        let address = names.nextAddress()
        addresses[key] = address
        return address
    }
}

// MARK: What it keeps

extension InMemoryAreaPostService {
    /// An open stream: what it reads, and where its updates go.
    struct Reader: Sendable {
        let cover: AreaCover
        let query: AreaPostQuery
        let continuation: AsyncStream<AreaPost<Body>.Update>.Continuation
    }

    /// The streams open now, by the number each was given in the order they came.
    struct Readers {
        var streams: [Int: Reader] = [:]
        var lastNumber = 0

        /// Keeps `reader` as an open stream, and returns its number.
        mutating func add(_ reader: Reader) -> Int {
            lastNumber += 1
            streams[lastNumber] = reader
            return lastNumber
        }
    }
}
