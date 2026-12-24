import Foundation
import NamusKitCore

/// The posts a feed shows: the latest version of each post from the updates that arrive, in any order, from any
/// number of sources, any number of times.
///
/// It keeps the latest version of each post, newest first, and equal dates by the lower ID.
///
/// It's a plain value: every date comes in with the update, so it reads no clock, and it logs nothing; the code that
/// applies the updates logs what changed, by counts.
public struct AreaFeedState<Body: Sendable & Hashable>: Sendable {
    /// The latest version of each post, by Core's one owner of the rules.
    private var latest = LatestVersions<Version>()

    /// Creates a state with no posts.
    public init() {}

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
    private struct Version: Versioned {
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
    private struct VersionKey: Hashable, Sendable {
        var author: PersonID
        var target: AreaPost<Body>.Target
    }
}
