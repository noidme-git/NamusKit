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
///   publish or a withdrawal that repeats the key, whatever that one names, changing nothing.
public actor InMemoryAreaPostService<Body: Sendable & Hashable>: AreaPostService {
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
    /// The streams open now, which the streams' own end removes, wherever it runs.
    private let readers = Mutex(Readers())
    /// Each publish's answer, under its key.
    private var publications: [AreaPost<Body>.WriteKey: AreaPost<Body>.Publication] = [:]
    /// The keys of the withdrawals made.
    private var withdrawals: Set<AreaPost<Body>.WriteKey> = []
    /// The address made for each replaceable post's key.
    private var addresses: [AreaPost<Body>.Key: AreaPost<Body>.Address] = [:]
    /// How many posts it has made.
    private var madeCount = 0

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
    /// then the posts and withdrawals that come while the stream is open.
    public func updates(
        in cover: AreaCover,
        matching query: AreaPostQuery
    ) async throws(AreaPostError) -> AsyncStream<AreaPost<Body>.Update> {
        let (stream, continuation) = AsyncStream.makeStream(of: AreaPost<Body>.Update.self)
        if query.includesStored {
            for post in state.posts where Self.reads(post, in: cover, matching: query) {
                continuation.yield(.post(post))
            }
        }
        continuation.yield(.endOfStoredPosts(isComplete: true))
        let id = readers.withLock { $0.add(Reader(cover: cover, query: query, continuation: continuation)) }
        continuation.onTermination = { [weak self] _ in
            self?.close(id)
        }
        return stream
    }

    /// The stored posts in `cover` that match `query`, newest first, after the cursor's place.
    ///
    /// - Throws: ``AreaPostError/malformed`` for a cursor it didn't give.
    public func page(
        in cover: AreaCover,
        matching query: AreaPostQuery,
        after cursor: AreaPost<Body>.Page.Cursor?
    ) async throws(AreaPostError) -> AreaPost<Body>.Page {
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
    public func posts(_ targets: Set<AreaPost<Body>.Target>) async throws(AreaPostError) -> [AreaPost<Body>] {
        state.posts.filter { post in
            targets.contains(.post(post.id)) || post.address.map { targets.contains(.address($0)) } ?? false
        }
    }

    /// Publishes `draft` as its author, dated now, once for `key`.
    public func publish(
        _ draft: AreaPost<Body>.Draft,
        key: AreaPost<Body>.WriteKey
    ) async throws(AreaPostError) -> AreaPost<Body>.Publication {
        if let answer = publications[key] {
            return answer
        }
        let post = make(draft)
        if state.apply(.post(post), at: now()) {
            handOn(.post(post), where: { Self.reads(post, in: $0.cover, matching: $0.query) })
        }
        let answer = AreaPost<Body>.Publication.posted(post)
        publications[key] = answer
        return answer
    }

    /// Withdraws `targets` as its author, dated now, once for `key`.
    public func withdraw(
        _ targets: Set<AreaPost<Body>.Target>,
        key: AreaPost<Body>.WriteKey
    ) async throws(AreaPostError) {
        guard !withdrawals.contains(key) else { return }
        let deletion = AreaPost<Body>.Deletion(author: author, targets: targets, date: now())
        _ = state.apply(.deletion(deletion), at: deletion.date)
        handOn(.deletion(deletion), where: { _ in true })
        withdrawals.insert(key)
    }

    // MARK: Helpers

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

    /// Hands `update` to the open streams `isFor` picks.
    private func handOn(_ update: AreaPost<Body>.Update, where isFor: (Reader) -> Bool) {
        let open = readers.withLock { Array($0.streams.values) }
        for reader in open where isFor(reader) {
            reader.continuation.yield(update)
        }
    }

    /// Forgets the stream `id` names, once it has ended.
    private nonisolated func close(_ id: Int) {
        readers.withLock { _ = $0.streams.removeValue(forKey: id) }
    }
}

extension InMemoryAreaPostService {
    /// An open stream: what it reads, and where its updates go.
    private struct Reader: Sendable {
        let cover: AreaCover
        let query: AreaPostQuery
        let continuation: AsyncStream<AreaPost<Body>.Update>.Continuation
    }

    /// The streams open now, by the number each was given.
    private struct Readers {
        var streams: [Int: Reader] = [:]
        var lastID = 0

        /// Keeps `reader` as an open stream, and returns its number.
        mutating func add(_ reader: Reader) -> Int {
            lastID += 1
            streams[lastID] = reader
            return lastID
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
