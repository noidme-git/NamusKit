import Foundation
import NamusKitCore
import NamusKitPlaces
import NamusKitTesting

// What the tests of area posts' services share: people, places, posts and drafts made in one line, and reading a
// stream a few updates at a time.

/// The next `count` updates of a read, or fewer if it ends first.
func take(
    _ count: Int,
    from updates: inout AsyncStream<AreaPost<String>.Update>.Iterator
) async -> [AreaPost<String>.Update] {
    var taken: [AreaPost<String>.Update] = []
    while taken.count < count, let update = await updates.next() {
        taken.append(update)
    }
    return taken
}

/// The people, places, posts and drafts the in-memory service's tests share: a feed of text posts in Jutland, and a
/// place far from it.
enum AreaSample {
    /// The person the service publishes as.
    static let author = person("me")
    /// Someone else, who posts in the same area.
    static let neighbour = person("neighbour")
    /// Where the posts are filed, unless a test says otherwise.
    static let here = AreaScope(Places.jutland, lengths: 3...6)
    /// A place on the other side of the world.
    static let farAway = AreaScope(Places.square, lengths: 3...6)
    /// The cover of the cell ``here`` is filed in.
    static let cover = AreaCover(cells: [here.cell])

    /// A service for ``author``, dated by `clock`.
    static func service(
        on clock: ManualClock,
        posts: [AreaPost<String>] = [],
        pageSize: Int = 100
    ) -> InMemoryAreaPostService<String> {
        InMemoryAreaPostService(author: author, posts: posts, pageSize: pageSize, now: { clock.date })
    }

    /// A person from text the test knows is admitted.
    static func person(_ text: String) -> PersonID {
        guard let person = PersonID(rawValue: text) else { preconditionFailure("A test person is refused: \(text)") }
        return person
    }

    /// A post's ID from text the test knows is admitted.
    static func id(_ text: String) -> AreaPost<String>.ID {
        guard let id = AreaPost<String>.ID(rawValue: text) else { preconditionFailure("A test ID is refused: \(text)") }
        return id
    }

    /// An address from text the test knows is admitted.
    static func address(_ text: String) -> AreaPost<String>.Address {
        guard let address = AreaPost<String>.Address(rawValue: text) else {
            preconditionFailure("A test address is refused: \(text)")
        }
        return address
    }

    /// A replaceable post's key from text the test knows is admitted.
    static func key(_ text: String) -> AreaPost<String>.Key {
        guard let key = AreaPost<String>.Key(rawValue: text) else {
            preconditionFailure("A test key is refused: \(text)")
        }
        return key
    }

    /// A write key from text the test knows is admitted.
    static func writeKey(_ text: String) -> AreaPost<String>.WriteKey {
        guard let key = AreaPost<String>.WriteKey(rawValue: text) else {
            preconditionFailure("A test write key is refused: \(text)")
        }
        return key
    }

    /// A post as a backend has it, by ``neighbour`` unless a test says otherwise, filed ``here``.
    static func post(
        _ id: String,
        by author: PersonID = neighbour,
        at date: Date,
        in scope: AreaScope = here,
        address: String? = nil,
        topics: Set<String> = [],
        labels: Set<String> = [],
        expiringAt expiration: Date? = nil
    ) -> AreaPost<String> {
        AreaPost(
            id: self.id(id),
            author: author,
            address: address.map(self.address),
            scope: scope,
            topics: topics,
            labels: labels,
            creationDate: date,
            expirationDate: expiration,
            body: "Post \(id)"
        )
    }

    /// A draft filed ``here``, stored unless a test says otherwise.
    static func draft(
        _ text: String,
        persistence: AreaPost<String>.Persistence = .stored,
        in scope: AreaScope = here,
        topics: Set<String> = [],
        expiringAt expiration: Date? = nil
    ) -> AreaPost<String>.Draft {
        AreaPost.Draft(body: text, scope: scope, persistence: persistence, topics: topics, expirationDate: expiration)
    }
}

extension AreaPost.Publication {
    /// The post, when it was posted rather than held for review.
    var posted: AreaPost? {
        if case .posted(let post) = self { post } else { nil }
    }
}
