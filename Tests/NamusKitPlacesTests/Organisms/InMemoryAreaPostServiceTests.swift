import Foundation
import NamusKitCore
import NamusKitPlaces
import NamusKitTesting
import Testing

/// The in-memory service's own behaviour: what it stores and how it pages, the answers it keeps for write keys, and the
/// controls a test scripts it with. The contract every ``AreaPostService`` keeps is checked in
/// InMemoryAreaPostServiceContractTests.swift.
@Suite("In-memory area posts: a backend in memory, and the controls a test scripts", .timeLimit(.minutes(1)))
struct InMemoryAreaPostServiceTests {
    /// The test's clock, whose date is the service's.
    let clock = ManualClock()

    // MARK: Storing and reading

    @Test("A read hands on the stored posts in the cover, newest first, then their end, then new posts as they come")
    func storedNewestFirstThenLive() async throws {
        let older = AreaSample.post("older", at: clock.date.addingTimeInterval(-120))
        let newer = AreaSample.post("newer", at: clock.date.addingTimeInterval(-60))
        let farAway = AreaSample.post("far", at: clock.date.addingTimeInterval(-30), in: AreaSample.farAway)
        let service = makeService(posts: [older, farAway, newer])

        var updates = try await service.updates(in: AreaSample.cover, matching: AreaPostQuery()).makeAsyncIterator()
        let stored = await take(3, from: &updates)
        #expect(stored == [.post(newer), .post(older), .endOfStoredPosts(isComplete: true)])

        let published = try #require(
            try await service.publish(AreaSample.draft("Found: a blue umbrella"), key: AreaSample.writeKey("found"))
                .posted
        )
        #expect(await updates.next() == .post(published))
    }

    @Test("Pages run newest first, and each starts after the last one's place: none repeats a post")
    func pagesWithoutRepeats() async throws {
        let posts = ownPosts(5)
        let service = makeService(posts: posts, pageSize: 2)

        let first = try await service.page(in: AreaSample.cover, matching: AreaPostQuery(), after: nil)
        #expect(first.posts == [posts[4], posts[3]])

        // Between the pages, a newer post comes and one on the next page is withdrawn: neither moves the next page.
        _ = try await service.publish(AreaSample.draft("Newest"), key: AreaSample.writeKey("newest"))
        try await service.withdraw([.post(posts[2].id)], key: AreaSample.writeKey("withdraw"))

        let second = try await service.page(in: AreaSample.cover, matching: AreaPostQuery(), after: first.next)
        #expect(second.posts == [posts[1], posts[0]])
        #expect(second.next == nil)
        #expect(first.isComplete && second.isComplete)
    }

    @Test("A page after a post that has gone since starts where that post was: none is skipped")
    func pageAfterAGonePost() async throws {
        let posts = ownPosts(4)
        let service = makeService(posts: posts, pageSize: 2)
        let first = try await service.page(in: AreaSample.cover, matching: AreaPostQuery(), after: nil)
        #expect(first.posts == [posts[3], posts[2]])

        try await service.withdraw([.post(posts[2].id)], key: AreaSample.writeKey("withdraw"))
        let second = try await service.page(in: AreaSample.cover, matching: AreaPostQuery(), after: first.next)
        #expect(second.posts == [posts[1], posts[0]])
    }

    @Test("Of posts with one date, a page runs by the lower ID, and the next starts after the last one's ID")
    func equalDatesPageByID() async throws {
        let posts = ["a", "b", "c"].map { AreaSample.post($0, at: clock.date.addingTimeInterval(-60)) }
        let service = makeService(posts: posts.reversed(), pageSize: 2)
        let first = try await service.page(in: AreaSample.cover, matching: AreaPostQuery(), after: nil)
        let second = try await service.page(in: AreaSample.cover, matching: AreaPostQuery(), after: first.next)
        #expect(first.posts == [posts[0], posts[1]])
        #expect(second.posts == [posts[2]])
    }

    @Test("A cursor the service didn't give is malformed")
    func unreadableCursorIsMalformed() async throws {
        let service = makeService()
        let cursor = try #require(AreaPost<String>.Page.Cursor(rawValue: "not a place"))
        await #expect(throws: AreaPostError.malformed) {
            try await service.page(in: AreaSample.cover, matching: AreaPostQuery(), after: cursor)
        }
    }

    @Test("Publishing again with a replaceable post's key replaces it: only the newest version is served")
    func replaceableKeepsNewest() async throws {
        let service = makeService()
        var draft = AreaSample.draft("Bicycle, blue", persistence: .replaceable(AreaSample.key("bicycle")))
        let first = try #require(try await service.publish(draft, key: AreaSample.writeKey("first")).posted)
        clock.advance(by: .seconds(60))
        draft.body = "Bicycle, blue, with lights"
        let second = try #require(try await service.publish(draft, key: AreaSample.writeKey("second")).posted)

        let address = try #require(first.address)
        #expect(second.address == address)
        #expect(second.id != first.id)
        #expect(await service.posts == [second])
        let page = try await service.page(in: AreaSample.cover, matching: AreaPostQuery(), after: nil)
        #expect(page.posts == [second])
        #expect(try await service.posts([.address(address)]) == [second])
        #expect(try await service.posts([.post(first.id)]) == [])
    }

    @Test("Another replaceable key is another address")
    func otherKeyOtherAddress() async throws {
        let service = makeService()
        let bicycle = try #require(try await service.publish(
            AreaSample.draft("Bicycle", persistence: .replaceable(AreaSample.key("bicycle"))),
            key: AreaSample.writeKey("bicycle")
        ).posted)
        let sofa = try #require(try await service.publish(
            AreaSample.draft("Sofa", persistence: .replaceable(AreaSample.key("sofa"))),
            key: AreaSample.writeKey("sofa")
        ).posted)
        #expect(bicycle.address != nil)
        #expect(sofa.address != nil)
        #expect(bicycle.address != sofa.address)
        #expect(Set(await service.posts) == [bicycle, sofa])
    }

    @Test("A write sent again with its key gets the first answer, and changes nothing more")
    func sameKeySameAnswer() async throws {
        let service = makeService()
        let key = AreaSample.writeKey("umbrella")
        let first = try await service.publish(AreaSample.draft("Found: a blue umbrella"), key: key)
        let again = try await service.publish(AreaSample.draft("Found: a red umbrella"), key: key)
        #expect(again == first)
        #expect(await service.posts.count == 1)

        // A withdrawal sent again after a newer version came doesn't withdraw that version.
        let draft = AreaSample.draft("Bicycle", persistence: .replaceable(AreaSample.key("bicycle")))
        let bicycle = try #require(try await service.publish(draft, key: AreaSample.writeKey("bicycle")).posted)
        let address = try #require(bicycle.address)
        let withdrawal = AreaSample.writeKey("withdraw")
        try await service.withdraw([.address(address)], key: withdrawal)
        clock.advance(by: .seconds(60))
        let republished = try #require(try await service.publish(draft, key: AreaSample.writeKey("again")).posted)
        try await service.withdraw([.address(address)], key: withdrawal)
        #expect(try await service.posts([.address(address)]) == [republished])
    }

    // MARK: Helpers

    /// `count` posts by ``AreaSample/author``, named "1" up, the later the higher, each ten seconds after the one
    /// before and all before now.
    func ownPosts(_ count: Int) -> [AreaPost<String>] {
        (1...count).map {
            AreaSample.post("\($0)", by: AreaSample.author, at: clock.date.addingTimeInterval(Double($0) * 10 - 100))
        }
    }

    /// A service for ``AreaSample/author``, dated by the test's clock.
    func makeService(posts: [AreaPost<String>] = [], pageSize: Int = 100) -> InMemoryAreaPostService<String> {
        InMemoryAreaPostService(
            author: AreaSample.author, posts: posts, pageSize: pageSize, now: { [clock] in clock.date }
        )
    }
}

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
