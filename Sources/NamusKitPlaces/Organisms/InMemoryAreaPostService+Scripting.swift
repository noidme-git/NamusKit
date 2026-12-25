import Synchronization

// What a test scripts an in-memory service with: what others do, and how the backend fails or is slow.

extension InMemoryAreaPostService {
    /// Stores a post someone else published, as the backend would, and hands it to the open streams that read it: one
    /// it keeps by the rules of an ``AreaFeedState``, so not a copy, an older version or one that has expired. Its own
    /// posts never take this one's ID or address.
    public func receive(_ post: AreaPost<Body>) {
        names.take(post)
        apply(post)
    }

    /// Applies a withdrawal someone else made, as the backend would: it removes only their own posts. It goes to
    /// every open stream.
    public func receive(_ deletion: AreaPost<Body>.Deletion) {
        apply(deletion)
    }

    /// Ends every stream open now, each with ``AreaPost/Update/ended(_:)`` as its last update: with no error, by
    /// default, as when a backend stops, or with `error`, as when a failure ends its reads. A read that starts later
    /// streams as before.
    public func endStreams(with error: AreaPostError? = nil) {
        let ended = readers.withLock { readers in
            defer { readers.streams = [:] }
            return Array(readers.streams.values)
        }
        for reader in ended {
            reader.continuation.yield(.ended(error))
            reader.continuation.finish()
        }
    }

    /// Makes every call of `kind` fail with `error` from now on, before it does anything, or work again when `error`
    /// is nil. A publish or a withdrawal whose key has its answer still gets that answer, as a backend gives what it
    /// kept for a key. A withdrawal set to fail with ``AreaPostError/copiesPending`` withdraws first, as that error
    /// says the backend did.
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
