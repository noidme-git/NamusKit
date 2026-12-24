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

    @Test("Its own posts never take the ID or the address of a post it was given or received")
    func madeNamesAreFresh() async throws {
        let given = AreaSample.post("post-1", at: clock.date.addingTimeInterval(-60), address: "address-1")
        let service = makeService(posts: [given])
        let received = AreaSample.post("post-2", at: clock.date.addingTimeInterval(-30))
        await service.receive(received)

        let found = AreaSample.draft("Found: a blue umbrella")
        let notice = try #require(try await service.publish(found, key: AreaSample.writeKey("found")).posted)
        let bicycle = try #require(try await service.publish(
            AreaSample.draft("Bicycle", persistence: .replaceable(AreaSample.key("bicycle"))),
            key: AreaSample.writeKey("bicycle")
        ).posted)
        #expect(Set(await service.posts) == [given, received, notice, bicycle])
        let address = try #require(bicycle.address)
        #expect(try await service.posts([.address(address)]) == [bicycle])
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
        AreaSample.service(on: clock, posts: posts, pageSize: pageSize)
    }
}

extension InMemoryAreaPostServiceTests {
    // MARK: Controls

    @Test("Every call is recorded as it arrives, in order, a failing one too")
    func requestsInOrder() async throws {
        let service = makeService()
        let query = AreaPostQuery(topics: ["found"])
        let draft = AreaSample.draft("Found: a blue umbrella")
        let target = AreaPost<String>.Target.post(AreaSample.id("post-1"))
        _ = try await service.updates(in: AreaSample.cover, matching: query)
        _ = try await service.page(in: AreaSample.cover, matching: query, after: nil)
        _ = try await service.posts([target])
        await service.setError(.refused, for: .publish)
        _ = try? await service.publish(draft, key: AreaSample.writeKey("refused"))
        try await service.withdraw([target], key: AreaSample.writeKey("withdraw"))

        #expect(await service.requests == [
            .updates(in: AreaSample.cover, matching: query),
            .page(in: AreaSample.cover, matching: query, after: nil),
            .posts([target]),
            .publish(draft, key: AreaSample.writeKey("refused")),
            .withdraw([target], key: AreaSample.writeKey("withdraw"))
        ])
        #expect(await service.requests.map(\.kind) == [.updates, .page, .posts, .publish, .withdraw])
    }

    @Test("An error set for a kind of call fails each call of it before it does anything, until it's cleared")
    func errorForItsKind() async throws {
        let service = makeService()
        let draft = AreaSample.draft("Found: a blue umbrella")
        let key = AreaSample.writeKey("umbrella")
        await service.setError(.rateLimited(retryAfter: .seconds(30)), for: .publish)
        await #expect(throws: AreaPostError.rateLimited(retryAfter: .seconds(30))) {
            try await service.publish(draft, key: key)
        }
        #expect(await service.posts.isEmpty)
        let page = try await service.page(in: AreaSample.cover, matching: AreaPostQuery(), after: nil)
        #expect(page.posts.isEmpty, "Another kind of call goes on")

        await service.setError(nil, for: .publish)
        let posted = try #require(try await service.publish(draft, key: key).posted)
        #expect(await service.posts == [posted])
    }

    @Test("A held kind of call waits until it's released, while other kinds go on")
    func holdAndRelease() async throws {
        let service = makeService()
        await service.hold(.publish)
        async let publication = service.publish(
            AreaSample.draft("Found: a blue umbrella"), key: AreaSample.writeKey("blue")
        )
        #expect(await eventually { await service.requests.count == 1 })
        #expect(await service.posts.isEmpty)
        let page = try await service.page(in: AreaSample.cover, matching: AreaPostQuery(), after: nil)
        #expect(page.posts.isEmpty)

        await service.release(.publish)
        let blue = try #require(try await publication.posted)
        let red = try #require(
            try await service.publish(AreaSample.draft("Found: a red umbrella"), key: AreaSample.writeKey("red")).posted
        )
        #expect(Set(await service.posts) == [blue, red], "Released, later calls don't wait")
    }

    @Test("Held calls released together go on in the order they arrived")
    func releasedInArrivalOrder() async throws {
        let service = makeService()
        await service.hold(.publish)
        let count = 8
        let made = try await withThrowingTaskGroup(of: (Int, AreaPost<String>.ID?).self) { group in
            for number in 1...count {
                group.addTask {
                    let draft = AreaSample.draft("Found: umbrella \(number)")
                    let publication = try await service.publish(draft, key: AreaSample.writeKey("umbrella-\(number)"))
                    return (number, publication.posted?.id)
                }
                #expect(await eventually { await service.requests.count == number })
            }
            await service.release(.publish)
            return try await group.reduce(into: [Int: AreaPost<String>.ID]()) { made, call in made[call.0] = call.1 }
        }
        let expected = (1...count).map { ($0, AreaSample.id("post-\($0)")) }
        #expect(made == Dictionary(uniqueKeysWithValues: expected), "The first to arrive is made first")
    }

    @Test("A held call cancelled while it waits fails, and the calls held with it still go on when released")
    func cancelledCallLeavesTheLine() async throws {
        let service = makeService()
        await service.hold(.publish)
        func found(_ thing: String) -> Task<AreaPost<String>.Publication, any Error> {
            Task { try await service.publish(AreaSample.draft("Found: \(thing)"), key: AreaSample.writeKey(thing)) }
        }
        let first = found("key")
        #expect(await eventually { await service.requests.count == 1 })
        let second = found("cat")
        #expect(await eventually { await service.requests.count == 2 })
        let third = found("hat")
        #expect(await eventually { await service.requests.count == 3 })

        second.cancel()
        await #expect(throws: AreaPostError.unavailable) { try await second.value }
        await service.release(.publish)
        let key = try #require(try await first.value.posted)
        let hat = try #require(try await third.value.posted)
        #expect(Set(await service.posts) == [key, hat])
    }

    @Test("A held call whose task is cancelled fails as unavailable")
    func cancelledWhileHeld() async throws {
        let service = makeService()
        await service.hold(.updates)
        let reading = Task { try await service.updates(in: AreaSample.cover, matching: AreaPostQuery()) }
        #expect(await eventually { await service.requests.count == 1 })
        reading.cancel()
        await #expect(throws: AreaPostError.unavailable) {
            _ = try await reading.value
        }
    }

    @Test("Unreachable, a read's stored posts end incomplete with none, and every other call is unavailable")
    func unreachableEndsIncomplete() async throws {
        let stored = AreaSample.post("stored", at: clock.date.addingTimeInterval(-60))
        let service = makeService(posts: [stored])
        await service.setReachable(false)

        var updates = try await service.updates(in: AreaSample.cover, matching: AreaPostQuery()).makeAsyncIterator()
        #expect(await updates.next() == .endOfStoredPosts(isComplete: false))
        await #expect(throws: AreaPostError.unavailable) {
            try await service.page(in: AreaSample.cover, matching: AreaPostQuery(), after: nil)
        }
        await #expect(throws: AreaPostError.unavailable) {
            try await service.posts([.post(stored.id)])
        }
        await #expect(throws: AreaPostError.unavailable) {
            try await service.publish(AreaSample.draft("Found: a blue umbrella"), key: AreaSample.writeKey("found"))
        }
        await #expect(throws: AreaPostError.unavailable) {
            try await service.withdraw([.post(stored.id)], key: AreaSample.writeKey("withdraw"))
        }

        await service.setReachable(true)
        var again = try await service.updates(in: AreaSample.cover, matching: AreaPostQuery()).makeAsyncIterator()
        let reachable = await take(2, from: &again)
        #expect(reachable == [.post(stored), .endOfStoredPosts(isComplete: true)])
    }

    @Test("Unreachable, an open stream gets nothing; reachable again, it gets what comes from then on")
    func unreachableHandsOnNothing() async throws {
        let service = makeService()
        var updates = try await service.updates(in: AreaSample.cover, matching: AreaPostQuery()).makeAsyncIterator()
        #expect(await updates.next() == .endOfStoredPosts(isComplete: true))

        await service.setReachable(false)
        let meanwhile = AreaSample.post("meanwhile", at: clock.date)
        await service.receive(meanwhile)
        await service.setReachable(true)
        let later = AreaSample.post("later", at: clock.date)
        await service.receive(later)

        #expect(await updates.next() == .post(later))
        #expect(Set(await service.posts) == [meanwhile, later], "What came meanwhile is stored")
    }

    @Test("Holding for review, a publish is answered held, and the post is served to no one")
    func heldWhenHolding() async throws {
        let service = makeService()
        var updates = try await service.updates(in: AreaSample.cover, matching: AreaPostQuery()).makeAsyncIterator()
        #expect(await updates.next() == .endOfStoredPosts(isComplete: true))

        await service.setHoldsForReview(true)
        let key = AreaSample.writeKey("sofa")
        let publication = try await service.publish(AreaSample.draft("Free: a sofa"), key: key)
        guard case .held(let held) = publication else {
            Issue.record("The post was published: \(publication)")
            return
        }
        #expect(held.author == AreaSample.author)
        #expect(await service.posts.isEmpty)
        #expect(try await service.posts([.post(held.id)]).isEmpty)

        await service.setHoldsForReview(false)
        #expect(try await service.publish(AreaSample.draft("Free: a sofa"), key: key) == publication)
        let chair = try #require(
            try await service.publish(AreaSample.draft("Free: a chair"), key: AreaSample.writeKey("chair")).posted
        )
        #expect(await updates.next() == .post(chair), "The held post never reached the stream")
    }

    @Test("A post someone else publishes is stored, and goes to the streams that read it, once")
    func receivedPostGoesToReaders() async throws {
        let service = makeService()
        let query = AreaPostQuery(topics: ["found"])
        var updates = try await service.updates(in: AreaSample.cover, matching: query).makeAsyncIterator()
        #expect(await updates.next() == .endOfStoredPosts(isComplete: true))

        let farAway = AreaSample.post("far", at: clock.date, in: AreaSample.farAway, topics: ["found"])
        let lost = AreaSample.post("lost", at: clock.date, topics: ["lost"])
        let found = AreaSample.post("found", at: clock.date, topics: ["found"])
        let more = AreaSample.post("more", at: clock.date, topics: ["found"])
        for post in [farAway, lost, found, found, more] {
            await service.receive(post)
        }

        let live = await take(2, from: &updates)
        #expect(live == [.post(found), .post(more)])
        #expect(Set(await service.posts) == [farAway, lost, found, more])
    }

    @Test("A withdrawal someone else makes removes their posts, and goes to the open streams")
    func receivedDeletionGoesToReaders() async throws {
        let theirs = AreaSample.post("theirs", at: clock.date.addingTimeInterval(-60))
        let service = makeService(posts: [theirs])
        var updates = try await service.updates(in: AreaSample.cover, matching: AreaPostQuery()).makeAsyncIterator()
        let stored = await take(2, from: &updates)
        #expect(stored == [.post(theirs), .endOfStoredPosts(isComplete: true)])

        let deletion = AreaPost<String>.Deletion(
            author: AreaSample.neighbour, targets: [.post(theirs.id)], date: clock.date
        )
        await service.receive(deletion)
        #expect(await updates.next() == .deletion(deletion))
        #expect(await service.posts.isEmpty)
    }
}
