import Foundation
import NamusKitCore

/// The posts a feed shows: the latest version of each post, from updates that arrive in any order, from any number of
/// sources, any number of times.
///
/// ```swift
/// var state = AreaFeedState<Notice>()
/// for await update in try await service.updates(in: cover, matching: query) {
///     if state.apply(update, at: now()) { show(state.posts) }
/// }
/// ```
///
/// - **A post counts once.** A copy that comes again, from the same source or another, changes nothing.
/// - **The newest version stays.** Of a replaceable post's versions, the one with the latest creation date stays, and
///   of two with one date, the one with the lower ID. An older version changes nothing, whenever it arrives, and so
///   does one older than a version that was deleted by ID or expired: that post has none until a newer one comes.
/// - **Only the author deletes.** A deletion counts only for its author's posts. By ID it removes that version and
///   keeps it out; at an address it removes the versions dated up to the deletion, now or when they arrive, while a
///   version dated after it comes back.
/// - **Dates are checked on arrival.** A post or a deletion dated more than the policy's allowed clock skew past the
///   moment it arrives is ignored, and so is a post that has expired by then, which stays out. ``advance(to:)``
///   removes the posts that expire while they're there; call it at ``nextExpirationDate``.
/// - **What's kept is bounded.** What's kept out is remembered up to the policy's tombstone capacity, the oldest
///   forgotten first. Past the capacity, the oldest post goes; it's only out of the window, so a copy of it may come
///   back.
///
/// It's a plain value: every date comes in with the update, so it reads no clock, and it logs nothing; the code that
/// applies the updates logs what changed, by counts.
public struct AreaFeedState<Body: Sendable & Hashable>: Sendable {
    /// How far ahead of its arrival a post may be dated, and how much a feed keeps.
    ///
    /// A policy holds its values as Core's reducer reads them, settled where it's made, so two policies that keep the
    /// same posts are equal.
    public struct Policy: Sendable, Hashable {
        /// The policy as Core's reducer keeps to it, which owns what each value means.
        fileprivate let rules: LatestVersions<Version>.Policy

        /// The most posts kept, the newest; nil keeps every one.
        public var capacity: Int? {
            rules.capacity
        }

        /// How far past the moment a post or a deletion arrives its date may be before it's ignored.
        public var allowedClockSkew: Duration {
            rules.allowedClockSkew
        }

        /// The most of each kind of post kept out that's remembered, the oldest forgotten first: posts deleted by ID,
        /// posts deleted or expired before a newer version came, and deletions at addresses.
        public var tombstoneCapacity: Int {
            rules.tombstoneCapacity
        }

        /// Creates a policy; either capacity below zero is kept as zero.
        ///
        /// - Parameters:
        ///   - capacity: The most posts kept, the newest; 1,000 by default, and nil keeps every one.
        ///   - allowedClockSkew: How far ahead of its arrival a post or a deletion may be dated; 15 minutes by
        ///     default.
        ///   - tombstoneCapacity: The most of each kind of post kept out that's remembered; 4,096 by default.
        public init(
            capacity: Int? = 1_000,
            allowedClockSkew: Duration = .seconds(900),
            tombstoneCapacity: Int = 4_096
        ) {
            rules = LatestVersions.Policy(
                capacity: capacity, allowedClockSkew: allowedClockSkew, tombstoneCapacity: tombstoneCapacity
            )
        }
    }

    /// The latest version of each post, by Core's one owner of the rules.
    private var latest: LatestVersions<Version>

    /// Creates a state with no posts.
    ///
    /// - Parameter policy: How far ahead a post may be dated, and how much is kept; by default the newest 1,000
    ///   posts, dated up to 15 minutes ahead.
    public init(policy: Policy = Policy()) {
        latest = LatestVersions(policy: policy.rules)
    }

    /// The latest version of each post, newest first, and equal dates by the lower ID.
    public var posts: [AreaPost<Body>] {
        latest.versions.map(\.post)
    }

    /// Applies an update that arrived at `date`, and returns whether ``posts`` changed. The ends of stored posts and
    /// of the stream change no posts.
    public mutating func apply(_ update: AreaPost<Body>.Update, at date: Date) -> Bool {
        switch update {
        case .post(let post):
            !latest.apply(.version(Version(post: post)), at: date).isEmpty
        case .deletion(let deletion):
            !latest.apply(.deletion(Self.deletion(deletion)), at: date).isEmpty
        case .endOfStoredPosts, .ended:
            false
        }
    }

    /// Removes the posts expired by `date`, keeps them out, and returns whether ``posts`` changed.
    public mutating func advance(to date: Date) -> Bool {
        !latest.advance(to: date).isEmpty
    }

    /// When the first of the posts there expires, if any does: the date to advance to next.
    public var nextExpirationDate: Date? {
        latest.nextExpirationDate
    }

    /// A deletion as Core's reducer sees it: its targets by ID, and its addresses as its author's.
    private static func deletion(_ deletion: AreaPost<Body>.Deletion) -> LatestVersions<Version>.Deletion {
        var ids: Set<String> = []
        var keys: Set<VersionKey> = []
        for target in deletion.targets {
            switch target {
            case .post(let id):
                ids.insert(id.rawValue)
            case .address:
                keys.insert(VersionKey(author: deletion.author, target: target))
            }
        }
        return LatestVersions.Deletion(ids: ids, keys: keys, by: deletion.author, at: deletion.date)
    }
}

extension AreaFeedState {
    /// A post as Core's reducer sees it: one version of the thing at its address, or a thing of its own.
    fileprivate struct Version: Versioned {
        let post: AreaPost<Body>

        var versionKey: VersionKey {
            VersionKey(author: post.author, target: post.address.map { .address($0) } ?? .post(post.id))
        }

        /// The ID's text, which orders two versions with one date.
        var versionID: String {
            post.id.rawValue
        }

        var versionAuthor: PersonID {
            post.author
        }

        var versionDate: Date {
            post.creationDate
        }

        var versionExpirationDate: Date? {
            post.expirationDate
        }
    }

    /// What a post's versions share: its author and its address, or, for a post that isn't replaceable, its ID.
    ///
    /// The author is part of it although a backend makes an address from its author, so a version that came with
    /// another author's address stays a post of its own.
    fileprivate struct VersionKey: Hashable, Sendable {
        var author: PersonID
        var target: AreaPost<Body>.Target
    }
}
