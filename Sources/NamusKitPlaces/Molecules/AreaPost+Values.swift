import Foundation
import NamusKitCore

extension AreaPost {
    /// How a backend keeps a post, and what publishing it again does.
    public enum Persistence: Sendable, Hashable {
        /// Handed to those reading now and never stored, such as a message in a live channel: a later reader never
        /// gets it, and it can't be withdrawn.
        case ephemeral
        /// Stored until it expires or is withdrawn: each publish is a post of its own.
        case stored
        /// Stored at an address made from its author and the key: publishing again with the key replaces it, and
        /// readers get only the newest version.
        case replaceable(Key)
    }

    /// A post before it's published: what its author writes. The service adds the rest: the ID, the author, which is
    /// its signer, the address of a replaceable post, and the creation date.
    public struct Draft: Sendable, Hashable {
        /// The feed's own content.
        public var body: Body
        /// Where it's filed.
        public var scope: AreaScope
        /// How the backend keeps it.
        public var persistence: Persistence
        /// What it's about.
        public var topics: Set<String>
        /// Coarse facts to narrow by.
        public var labels: Set<String>
        /// When it stops being served; nil for a post that lasts until it's withdrawn.
        public var expirationDate: Date?

        /// Creates a draft.
        ///
        /// - Parameters:
        ///   - body: The feed's own content.
        ///   - scope: Where it's filed.
        ///   - persistence: How the backend keeps it: stored, by default.
        ///   - topics: What it's about; none by default.
        ///   - labels: Coarse facts to narrow by; none by default.
        ///   - expirationDate: When it stops being served; nil by default, for a post that lasts.
        public init(
            body: Body,
            scope: AreaScope,
            persistence: Persistence = .stored,
            topics: Set<String> = [],
            labels: Set<String> = [],
            expirationDate: Date? = nil
        ) {
            self.body = body
            self.scope = scope
            self.persistence = persistence
            self.topics = topics
            self.labels = labels
            self.expirationDate = expirationDate
        }
    }

    /// What a withdrawal names: one version of a post, or every version at an address.
    public enum Target: Sendable, Hashable {
        /// The version with this ID.
        case post(ID)
        /// Every version at this address, dated up to the withdrawal.
        case address(Address)
    }

    /// A withdrawal, as a reader gets it: its author's, of these targets, made at a date. Only a post's own author's
    /// withdrawal removes it.
    public struct Deletion: Sendable, Hashable {
        /// Who withdrew the targets.
        public var author: PersonID
        /// What was withdrawn.
        public var targets: Set<Target>
        /// When it was withdrawn: an address's versions dated up to it are gone, and a later one is served again.
        public var date: Date

        /// Creates a withdrawal as a backend gave it.
        public init(author: PersonID, targets: Set<Target>, date: Date) {
            self.author = author
            self.targets = targets
            self.date = date
        }
    }

    /// What a stream of an area's posts hands on: the stored posts, the end of them, then new posts and withdrawals as
    /// they come, and last of all its end.
    public enum Update: Sendable, Hashable {
        /// A post: a stored one, or one just published.
        case post(AreaPost)
        /// A withdrawal of posts.
        case deletion(Deletion)
        /// The end of the stored posts. False when no source answered, so the stream is still connecting rather than
        /// finding the area empty.
        case endOfStoredPosts(isComplete: Bool)
        /// The stream's last update: nil when it ended because the service stopped, or the error that ended it.
        case ended(AreaPostError?)
    }

    /// One page of stored posts, newest first.
    public struct Page: Sendable, Hashable {
        /// Where a page ended, for the next one to start after: the backend's own text, of 1 byte to 4 KiB of UTF-8,
        /// which the app passes back as it is, and never reads or shows.
        public struct Cursor: RawRepresentable, Sendable, Hashable { // swiftlint:disable:this nesting - the page's own
            /// The most bytes of UTF-8 a cursor holds.
            private static var maximumByteCount: Int { 4_096 }

            /// The backend's text.
            public let rawValue: String

            /// Creates a cursor from the backend's text; nil for empty text or text over 4 KiB.
            public init?(rawValue: String) {
                guard !rawValue.isEmpty, rawValue.utf8.count <= Self.maximumByteCount else { return nil }
                self.rawValue = rawValue
            }
        }

        /// The page's posts, newest first.
        public var posts: [AreaPost]
        /// Where the next, older page starts; nil when there are no older posts.
        public var next: Cursor?
        /// Whether every source answered: false when one didn't, so a post it holds may be missing from the page.
        public var isComplete: Bool

        /// Creates a page as a backend gave it.
        public init(posts: [AreaPost], next: Cursor?, isComplete: Bool) {
            self.posts = posts
            self.next = next
            self.isComplete = isComplete
        }
    }

    /// What publishing a draft gave.
    public enum Publication: Sendable, Hashable {
        /// The post is published, as the backend keeps it.
        case posted(AreaPost)
        /// The backend took the post for review: it isn't served to anyone yet, and may never be.
        case held(AreaPost)
    }
}
