import Foundation
import NamusKitCore
import NamusKitPlaces
import NamusKitTesting
import Testing

/// The contract every ``AreaPostService`` keeps, as its documentation writes it, checked on the in-memory service:
/// the author is the signer, reads keep to the cover and the query, ephemeral posts are never stored, expired posts
/// are never served, a withdrawn address serves nothing up to the withdrawal, a replaceable post's writes take effect
/// in the order they're made, a write is answered once for its key, and a stream ends with its last update.
@Suite("In-memory area posts keep the area post service's contract", .timeLimit(.minutes(1)))
struct InMemoryAreaPostServiceContractTests {
    /// The test's clock, whose date is the service's.
    let clock = ManualClock()

    @Test("The author is the service's signer: its posts are its author's, and a withdrawal removes only theirs")
    func authorIsTheSigner() async throws {
        let theirs = AreaSample.post("theirs", at: clock.date.addingTimeInterval(-60))
        let service = makeService(posts: [theirs])
        let mine = try #require(
            try await service.publish(AreaSample.draft("Mine"), key: AreaSample.writeKey("mine")).posted
        )
        #expect(mine.author == AreaSample.author)

        try await service.withdraw([.post(theirs.id), .post(mine.id)], key: AreaSample.writeKey("withdraw"))
        #expect(await service.posts == [theirs])
    }

    @Test("Reads hand on only the posts in the cover that match every field of the query, with any of its values")
    func readsKeepToTheCoverAndTheQuery() async throws {
        let since = clock.date.addingTimeInterval(-100)
        func post(
            _ id: String,
            by author: PersonID = AreaSample.neighbour,
            at seconds: TimeInterval = -50,
            in scope: AreaScope = AreaSample.here,
            topics: Set<String> = ["bikes"],
            labels: Set<String> = ["free"]
        ) -> AreaPost<String> {
            AreaSample.post(
                id, by: author, at: clock.date.addingTimeInterval(seconds), in: scope, topics: topics, labels: labels
            )
        }
        let match = post("match", topics: ["cars"], labels: ["free", "new"])
        let stored = [
            match,
            post("far", in: AreaSample.farAway),
            post("other topic", topics: ["books"]),
            post("other label", labels: ["sold"]),
            post("other author", by: AreaSample.author),
            post("too old", at: -101)
        ]
        let service = makeService(posts: stored)
        let query = AreaPostQuery(
            topics: ["bikes", "cars"], labels: ["free"], authors: [AreaSample.neighbour], since: since
        )

        let page = try await service.page(in: AreaSample.cover, matching: query, after: nil)
        #expect(page.posts == [match])
        var updates = try await service.updates(in: AreaSample.cover, matching: query).makeAsyncIterator()
        let reads = await take(2, from: &updates)
        #expect(reads == [.post(match), .endOfStoredPosts(isComplete: true)])

        let live = post("live", at: 0)
        await service.receive(post("live far", at: 0, in: AreaSample.farAway))
        await service.receive(post("live other topic", at: 0, topics: ["books"]))
        await service.receive(live)
        #expect(await updates.next() == .post(live))
    }

    @Test("A read that leaves out stored posts starts at their end")
    func withoutStoredStartsAtTheEnd() async throws {
        let service = makeService(posts: [AreaSample.post("stored", at: clock.date.addingTimeInterval(-60))])
        let query = AreaPostQuery(includesStored: false)
        var updates = try await service.updates(in: AreaSample.cover, matching: query).makeAsyncIterator()
        #expect(await updates.next() == .endOfStoredPosts(isComplete: true))

        let live = AreaSample.post("live", at: clock.date)
        await service.receive(live)
        #expect(await updates.next() == .post(live))
    }

    @Test("An ephemeral post goes only to the streams open when it's published, and is never stored")
    func ephemeralNeverStored() async throws {
        let service = makeService()
        var updates = try await service.updates(in: AreaSample.cover, matching: AreaPostQuery()).makeAsyncIterator()
        #expect(await updates.next() == .endOfStoredPosts(isComplete: true))

        let draft = AreaSample.draft("Anyone near the station?", persistence: .ephemeral)
        let message = try #require(try await service.publish(draft, key: AreaSample.writeKey("message")).posted)
        #expect(await updates.next() == .post(message))
        #expect(await service.posts.isEmpty)
        #expect(try await service.page(in: AreaSample.cover, matching: AreaPostQuery(), after: nil).posts.isEmpty)
        #expect(try await service.posts([.post(message.id)]).isEmpty)
        var later = try await service.updates(in: AreaSample.cover, matching: AreaPostQuery()).makeAsyncIterator()
        #expect(await later.next() == .endOfStoredPosts(isComplete: true))
    }

    @Test("Withdrawing an ephemeral post is unsupported, and keeps nothing for the key")
    func withdrawEphemeralUnsupported() async throws {
        let service = makeService()
        let draft = AreaSample.draft("Anyone near the station?", persistence: .ephemeral)
        let message = try #require(try await service.publish(draft, key: AreaSample.writeKey("message")).posted)
        let key = AreaSample.writeKey("withdraw")
        await #expect(throws: AreaPostError.unsupported) {
            try await service.withdraw([.post(message.id)], key: key)
        }

        let stored = try #require(
            try await service.publish(AreaSample.draft("Stored"), key: AreaSample.writeKey("stored")).posted
        )
        try await service.withdraw([.post(stored.id)], key: key)
        #expect(await service.posts.isEmpty, "The key had no answer, so the next withdrawal under it was made")
    }

    @Test("An expired post is never served: not by a page, a stream or posts(_:), from its expiration date on")
    func expiredNeverServed() async throws {
        let expiring = AreaSample.post(
            "expiring", at: clock.date.addingTimeInterval(-60), expiringAt: clock.date.addingTimeInterval(60)
        )
        let service = makeService(posts: [expiring])
        #expect(await service.posts == [expiring])

        clock.advance(by: .seconds(60))
        #expect(await service.posts.isEmpty)
        #expect(try await service.page(in: AreaSample.cover, matching: AreaPostQuery(), after: nil).posts.isEmpty)
        #expect(try await service.posts([.post(expiring.id)]).isEmpty)
        var updates = try await service.updates(in: AreaSample.cover, matching: AreaPostQuery()).makeAsyncIterator()
        #expect(await updates.next() == .endOfStoredPosts(isComplete: true))

        // A post that has expired when it comes, published or received, goes to no stream.
        let draft = AreaSample.draft("Gone at once", expiringAt: clock.date)
        _ = try await service.publish(draft, key: AreaSample.writeKey("gone"))
        await service.receive(AreaSample.post("late", at: clock.date.addingTimeInterval(-120), expiringAt: clock.date))
        let live = AreaSample.post("live", at: clock.date)
        await service.receive(live)
        #expect(await updates.next() == .post(live))
        #expect(await service.posts == [live])
    }

    @Test("A withdrawn address serves nothing dated up to the withdrawal, and a version published later comes back")
    func withdrawByAddress() async throws {
        let service = makeService()
        var updates = try await service.updates(in: AreaSample.cover, matching: AreaPostQuery()).makeAsyncIterator()
        #expect(await updates.next() == .endOfStoredPosts(isComplete: true))
        let draft = AreaSample.draft("Bicycle", persistence: .replaceable(AreaSample.key("bicycle")))
        let first = try #require(try await service.publish(draft, key: AreaSample.writeKey("first")).posted)
        clock.advance(by: .seconds(60))
        let second = try #require(try await service.publish(draft, key: AreaSample.writeKey("second")).posted)
        let address = try #require(first.address)

        try await service.withdraw([.address(address)], key: AreaSample.writeKey("withdraw"))
        let withdrawal = AreaPost<String>.Deletion(
            author: AreaSample.author, targets: [.address(address)], date: clock.date
        )
        let live = await take(3, from: &updates)
        #expect(live == [.post(first), .post(second), .deletion(withdrawal)])
        #expect(await service.posts.isEmpty)
        #expect(try await service.posts([.address(address)]).isEmpty)

        clock.advance(by: .seconds(60))
        let third = try #require(try await service.publish(draft, key: AreaSample.writeKey("third")).posted)
        #expect(third.address == address)
        #expect(await updates.next() == .post(third))
        #expect(try await service.posts([.address(address)]) == [third])
    }

    @Test(
        "A publish that throws leaves its key without an answer: sent again with its key, it's made, once",
        arguments: [AreaPostError.unauthorized, .limitReached, .refused, .rateLimited(retryAfter: nil)]
    )
    func failedPublishTriedAgain(error: AreaPostError) async throws {
        let service = makeService()
        let draft = AreaSample.draft("Found: a blue umbrella")
        let key = AreaSample.writeKey("umbrella")
        await service.setReachable(false)
        await #expect(throws: AreaPostError.unavailable) {
            try await service.publish(draft, key: key)
        }
        await service.setReachable(true)
        await service.setError(error, for: .publish)
        await #expect(throws: error) {
            try await service.publish(draft, key: key)
        }
        await service.setError(nil, for: .publish)

        let first = try await service.publish(draft, key: key)
        #expect(try await service.publish(draft, key: key) == first)
        #expect(await service.posts.count == 1)
    }

    @Test(
        "A withdrawal that throws leaves its key without an answer: sent again with its key, it's made, once",
        arguments: [AreaPostError.unauthorized, .refused, .rateLimited(retryAfter: nil)]
    )
    func failedWithdrawalTriedAgain(error: AreaPostError) async throws {
        let service = makeService()
        let draft = AreaSample.draft("Bicycle", persistence: .replaceable(AreaSample.key("bicycle")))
        let bicycle = try #require(try await service.publish(draft, key: AreaSample.writeKey("bicycle")).posted)
        let address = try #require(bicycle.address)
        let key = AreaSample.writeKey("withdraw")
        await service.setReachable(false)
        await #expect(throws: AreaPostError.unavailable) {
            try await service.withdraw([.address(address)], key: key)
        }
        await service.setReachable(true)
        await service.setError(error, for: .withdraw)
        await #expect(throws: error) {
            try await service.withdraw([.address(address)], key: key)
        }
        await service.setError(nil, for: .withdraw)
        #expect(await service.posts == [bicycle])

        try await service.withdraw([.address(address)], key: key)
        #expect(await service.posts.isEmpty)
        clock.advance(by: .seconds(60))
        let again = try #require(try await service.publish(draft, key: AreaSample.writeKey("again")).posted)
        try await service.withdraw([.address(address)], key: key)
        #expect(await service.posts == [again], "Sent again, the withdrawal isn't made twice")
    }

    @Test("A withdrawal pending at the copies is made: sent again with its key, a version published since stays")
    func withdrawalPendingAtTheCopiesIsMade() async throws {
        let service = makeService()
        let draft = AreaSample.draft("Bicycle", persistence: .replaceable(AreaSample.key("bicycle")))
        let bicycle = try #require(try await service.publish(draft, key: AreaSample.writeKey("bicycle")).posted)
        let address = try #require(bicycle.address)
        let key = AreaSample.writeKey("withdraw")
        await service.setError(.copiesPending, for: .withdraw)

        await #expect(throws: AreaPostError.copiesPending) {
            try await service.withdraw([.address(address)], key: key)
        }
        #expect(await service.posts.isEmpty, "The backend withdrew it")

        clock.advance(by: .seconds(60))
        let again = try #require(try await service.publish(draft, key: AreaSample.writeKey("again")).posted)
        await #expect(throws: AreaPostError.copiesPending) {
            try await service.withdraw([.address(address)], key: key)
        }
        await service.setError(nil, for: .withdraw)
        try await service.withdraw([.address(address)], key: key)
        #expect(await service.posts == [again])
    }

    @Test(
        "A key whose write succeeded gets that answer again while the backend fails, and the write isn't made again",
        arguments: [AreaPostError.unauthorized, .limitReached, .refused, .rateLimited(retryAfter: nil)]
    )
    func succeededWriteAnsweredWhileFailing(error: AreaPostError) async throws {
        let service = makeService()
        let draft = AreaSample.draft("Bicycle", persistence: .replaceable(AreaSample.key("bicycle")))
        let key = AreaSample.writeKey("bicycle")
        let first = try await service.publish(draft, key: key)
        let address = try #require(first.posted?.address)
        let withdrawal = AreaSample.writeKey("withdraw")
        try await service.withdraw([.address(address)], key: withdrawal)
        clock.advance(by: .seconds(60))
        let again = try #require(try await service.publish(draft, key: AreaSample.writeKey("again")).posted)

        await service.setReachable(false)
        #expect(try await service.publish(draft, key: key) == first)
        try await service.withdraw([.address(address)], key: withdrawal)
        await service.setReachable(true)
        await service.setError(error, for: .publish)
        await service.setError(error, for: .withdraw)
        #expect(try await service.publish(draft, key: key) == first)
        try await service.withdraw([.address(address)], key: withdrawal)
        #expect(await service.posts == [again], "Neither write was made again")
    }

    // MARK: Helpers

    /// A service for ``AreaSample/author``, dated by the test's clock.
    func makeService(posts: [AreaPost<String>] = []) -> InMemoryAreaPostService<String> {
        AreaSample.service(on: clock, posts: posts)
    }
}

// MARK: How a stream ends

extension InMemoryAreaPostServiceContractTests {
    @Test("A stream ends with ended, its last update, when the service ends it; a read started later streams")
    func streamEndsWithEnded() async throws {
        let service = makeService()
        var updates = try await service.updates(in: AreaSample.cover, matching: AreaPostQuery()).makeAsyncIterator()
        #expect(await updates.next() == .endOfStoredPosts(isComplete: true))
        await service.endStreams()
        #expect(await updates.next() == .ended(nil))
        #expect(await updates.next() == nil)
        #expect(service.watcherCount == 0)

        var later = try await service.updates(in: AreaSample.cover, matching: AreaPostQuery()).makeAsyncIterator()
        #expect(await later.next() == .endOfStoredPosts(isComplete: true))
        await service.endStreams(with: .unauthorized)
        #expect(await later.next() == .ended(.unauthorized))
    }

    @Test("When the consumer stops iterating, by being cancelled or by letting the stream go, the read ends with it")
    func readEndsWhenTheConsumerStops() async throws {
        let service = makeService()
        let reading = Task {
            for await _ in try await service.updates(in: AreaSample.cover, matching: AreaPostQuery()) {}
        }
        #expect(await eventually { service.watcherCount == 1 })
        reading.cancel()
        _ = await reading.result
        #expect(service.watcherCount == 0)

        do {
            let updates = try await service.updates(in: AreaSample.cover, matching: AreaPostQuery())
            for await update in updates where update == .endOfStoredPosts(isComplete: true) {
                break
            }
        }
        #expect(await eventually { service.watcherCount == 0 })
    }
}

// MARK: Writes at an address in one second

extension InMemoryAreaPostServiceContractTests {
    @Test("A replaceable post's new version made in the second of the one before is dated after it, and is served")
    func newVersionInTheSameSecondIsServed() async throws {
        let service = makeService()
        var draft = AreaSample.draft("Bicycle", persistence: .replaceable(AreaSample.key("bicycle")))
        let first = try #require(try await service.publish(draft, key: AreaSample.writeKey("first")).posted)
        draft.body = "Bicycle, with lights"
        let second = try #require(try await service.publish(draft, key: AreaSample.writeKey("second")).posted)
        let address = try #require(first.address)

        #expect(second.creationDate > first.creationDate)
        #expect(await service.posts == [second])
        #expect(try await service.posts([.address(address)]) == [second])
    }

    @Test("A withdrawal made in the second of a version dated ahead of the clock still takes it")
    func withdrawalTakesAVersionDatedAhead() async throws {
        let service = makeService()
        let draft = AreaSample.draft("Bicycle", persistence: .replaceable(AreaSample.key("bicycle")))
        _ = try await service.publish(draft, key: AreaSample.writeKey("first"))
        let second = try #require(try await service.publish(draft, key: AreaSample.writeKey("second")).posted)
        let address = try #require(second.address)
        try #require(second.creationDate > clock.date)

        try await service.withdraw([.address(address)], key: AreaSample.writeKey("withdraw"))

        #expect(await service.posts.isEmpty)
        #expect(try await service.posts([.address(address)]).isEmpty)
    }

    @Test("A version published in the second its address was withdrawn is dated after the withdrawal, and is served")
    func versionAfterAWithdrawalInTheSameSecondIsServed() async throws {
        let service = makeService()
        let draft = AreaSample.draft("Bicycle", persistence: .replaceable(AreaSample.key("bicycle")))
        let first = try #require(try await service.publish(draft, key: AreaSample.writeKey("first")).posted)
        let address = try #require(first.address)
        try await service.withdraw([.address(address)], key: AreaSample.writeKey("withdraw"))

        let again = try #require(try await service.publish(draft, key: AreaSample.writeKey("again")).posted)

        #expect(again.creationDate > first.creationDate)
        #expect(await service.posts == [again])
        #expect(try await service.posts([.address(address)]) == [again])
    }
}
