/// Where an app reads and publishes posts filed in an area, whatever backend carries them: relays, a server of its
/// own, or ``AreaPost`` values in memory for tests and previews.
///
/// ```swift
/// let cover = AreaCover(Region(center: here.coordinate, radius: .kilometers(5)))
/// for await update in try await service.updates(in: cover, matching: AreaPostQuery(topics: ["found"])) {
///     switch update {
///     case .post(let post): show(post)
///     case .deletion(let deletion): remove(deletion)
///     case .endOfStoredPosts(let isComplete): finishLoading(isComplete)
///     case .ended: break
///     }
/// }
/// ```
///
/// Every service keeps this contract, and its tests check it:
///
/// - **The author is the service's signer.** A draft names no author: every post a service publishes is by the person
///   it signs for, and a withdrawal removes only that person's posts.
/// - **Reads keep to the cover and the query.** Every post a read hands on is in the cover
///   (``AreaCover/contains(_:)``) and matches the query.
/// - **An ephemeral post is never stored.** It goes only to the streams reading when it's published: no page, no later
///   stream and no ``posts(_:)`` returns it, and withdrawing it throws ``AreaPostError/unsupported``.
/// - **An expired post is never served,** by a stream, a page or ``posts(_:)``.
/// - **A withdrawn address serves nothing dated up to the withdrawal,** and a version published at it later is served
///   again.
/// - **A replaceable post's writes take effect in the order they're made,** however soon one follows another. Of two
///   versions with one date a reader keeps the lower ID, and a withdrawal takes what's dated up to it
///   (``AreaFeedState``), so a service dates a new version after the last version and withdrawal it wrote at the
///   address, a second on when the clock hasn't moved that far, and a withdrawal of an address no earlier than the
///   last version it wrote there.
/// - **A write is answered once for its key.** A publish or a withdrawal sent again with a key whose write succeeded
///   (a publication, or a withdrawal done) gets that answer again and never posts twice. A write that throws leaves its
///   key without an answer, so sending the key again tries the same write again, as after logging in
///   (``AreaPostError/unauthorized``) or waiting (``AreaPostError/rateLimited(retryAfter:)``). A withdrawal that
///   throws ``AreaPostError/copiesPending`` is made at the backend: sent again with its key, it reaches only the copies
///   elsewhere still to take it, so a version published at an address since stays served.
/// - **A stream ends with ``AreaPost/Update/ended(_:)``,** its last update, when the service stops. When the consumer
///   stops iterating first, the service ends the read itself, so a read never outlives the code that reads it.
///
/// The service's own adapter logs what it does, by counts and codes: never a post's body, author, words or cells.
public protocol AreaPostService<Body>: Sendable {
    /// The feed's own content.
    associatedtype Body: Sendable & Hashable

    /// The posts in `cover` that match `query`: the stored ones newest first, unless the query leaves them out, then
    /// ``AreaPost/Update/endOfStoredPosts(isComplete:)``, then new posts and withdrawals as they come, until
    /// ``AreaPost/Update/ended(_:)``.
    ///
    /// - Throws: An ``AreaPostError`` when the read can't start, such as ``AreaPostError/unavailable``.
    func updates(
        in cover: AreaCover,
        matching query: AreaPostQuery
    ) async throws(AreaPostError) -> AsyncStream<AreaPost<Body>.Update>

    /// One page of the stored posts in `cover` that match `query`, newest first: the newest page without a cursor,
    /// and the one older than a page with `cursor`, its ``AreaPost/Page/next``.
    ///
    /// - Throws: An ``AreaPostError`` when no page could be read, such as ``AreaPostError/unavailable``.
    func page(
        in cover: AreaCover,
        matching query: AreaPostQuery,
        after cursor: AreaPost<Body>.Page.Cursor?
    ) async throws(AreaPostError) -> AreaPost<Body>.Page

    /// The posts with these IDs, and the newest version at each of these addresses, wherever they're filed: those
    /// served, so none expired or withdrawn.
    ///
    /// - Throws: An ``AreaPostError`` when they couldn't be read, such as ``AreaPostError/unavailable``.
    func posts(_ targets: Set<AreaPost<Body>.Target>) async throws(AreaPostError) -> [AreaPost<Body>]

    /// Publishes `draft`, signed as the service's signer, once for `key`.
    ///
    /// - Returns: The post as published, or as held for review.
    /// - Throws: An ``AreaPostError`` when the backend refused the post or couldn't be reached.
    func publish(
        _ draft: AreaPost<Body>.Draft,
        key: AreaPost<Body>.WriteKey
    ) async throws(AreaPostError) -> AreaPost<Body>.Publication

    /// Withdraws `targets`, once for `key`: one version by its ID, or every version at an address dated up to the
    /// withdrawal, which is dated no earlier than the last version the service published there.
    ///
    /// - Throws: ``AreaPostError/unsupported`` for an ephemeral post; ``AreaPostError/copiesPending`` when the backend
    ///   has withdrawn them but copies elsewhere may take the withdrawal only later, so the same key goes again; and
    ///   another ``AreaPostError`` when the backend refused the withdrawal or couldn't be reached.
    func withdraw(_ targets: Set<AreaPost<Body>.Target>, key: AreaPost<Body>.WriteKey) async throws(AreaPostError)
}
