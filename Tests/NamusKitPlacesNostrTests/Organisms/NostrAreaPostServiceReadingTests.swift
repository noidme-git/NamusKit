import Foundation
import NamusKitCore
import NamusKitNostr
import NamusKitPlaces
import NamusKitPlacesNostr
import NamusKitTesting
import Testing

/// Reading an area from the relays: a live read with the deletions made while it's open, pages that walk back through
/// the stored posts with the relays' cursor, and lookups by ID and address, every event read back checked.
@Suite("Area posts are read from the relays, checked", .timeLimit(.minutes(1)))
struct NostrAreaPostServiceReadingTests {
    let harness = ServiceHarness()
    var clock: ManualClock { harness.clock }
    var relay: InMemoryRelay { harness.relay }

    /// Publishes a neighbour's notice now, as bob.
    func neighbourPosts(
        _ text: String,
        in scope: AreaScope = ServiceSample.scope(),
        topics: Set<String> = []
    ) async throws -> AreaPost<Notice> {
        try await harness.service(signedBy: ServiceSample.bob)
            .publish(ServiceSample.draft(text, in: scope, topics: topics), key: ServiceSample.writeKey(text)).post
    }

    /// Publishes an event as bob, signed but written by hand, to the relay.
    func publishByHand(content: String, cells: [String]) async throws {
        let unsigned = UnsignedEvent(
            author: ServiceSample.bob.publicKey, kind: NoticeCodec.stored,
            tags: cells.map { Event.Tag("g", [$0]) }, content: content, createdAt: clock.date
        )
        let event = try await unsigned.signed(by: FakeSigner(ServiceSample.bob))
        _ = await relay.publish(event, plan: PublishPlan())
    }

    // MARK: Updates

    @Test("A read hands on the stored posts in the cover that match the query, then their end, then new ones")
    func readKeepsToTheCoverAndTheQuery() async throws {
        let match = try await neighbourPosts("Bikes", topics: ["bikes"])
        _ = try await neighbourPosts("Far", in: ServiceSample.scope(ServiceSample.farAway), topics: ["bikes"])
        _ = try await neighbourPosts("Books", topics: ["books"])
        let service = harness.service()

        var updates = try await service.updates(in: ServiceSample.cover, matching: AreaPostQuery(topics: ["bikes"]))
            .makeAsyncIterator()
        #expect(await updates.next() == .post(match))
        #expect(await updates.next() == .endOfStoredPosts(isComplete: true))

        clock.advance(by: .seconds(1))
        _ = try await neighbourPosts("Far later", in: ServiceSample.scope(ServiceSample.farAway), topics: ["bikes"])
        let live = try await neighbourPosts("Bikes later", topics: ["bikes"])
        #expect(await updates.next() == .post(live))
    }

    @Test("A read and a page hand on only the posts in the cover that match the query, though the relay sends others")
    func readsCheckWhatTheRelaySends() async throws {
        let match = try await neighbourPosts("Bikes", topics: ["bikes"])
        _ = try await neighbourPosts("Far", in: ServiceSample.scope(ServiceSample.farAway), topics: ["bikes"])
        _ = try await neighbourPosts("Books", topics: ["books"])
        let service = harness.service(over: FilterIgnoringRelay(relay))
        let query = AreaPostQuery(topics: ["bikes"])

        var updates = try await service.updates(in: ServiceSample.cover, matching: query).makeAsyncIterator()
        #expect(await updates.next() == .post(match))
        #expect(await updates.next() == .endOfStoredPosts(isComplete: true))
        #expect(try await service.page(in: ServiceSample.cover, matching: query, after: nil).posts == [match])
    }

    @Test("A read that leaves out the stored posts starts at their end")
    func withoutStoredStartsAtTheEnd() async throws {
        _ = try await neighbourPosts("Stored")
        let service = harness.service()

        var updates = try await service.updates(in: ServiceSample.cover, matching: AreaPostQuery(includesStored: false))
            .makeAsyncIterator()

        #expect(await updates.next() == .endOfStoredPosts(isComplete: true))
    }

    @Test("Events that aren't the feed's posts are skipped: a broken chain, or a body the codec refuses")
    func eventsThatArentPostsAreSkipped() async throws {
        try await publishByHand(content: "Broken chain", cells: ["u5p", "u4pr"])
        try await publishByHand(content: "", cells: ["u4p", "u4pr"])
        let service = harness.service()

        var updates = try await service.updates(in: ServiceSample.cover, matching: AreaPostQuery()).makeAsyncIterator()

        #expect(await updates.next() == .endOfStoredPosts(isComplete: true))
        #expect(try await service.page(in: ServiceSample.cover, matching: AreaPostQuery(), after: nil).posts.isEmpty)
    }

    @Test("A withdrawal made while a read is open reaches it as a deletion, by its author, of what it names")
    func readGetsDeletions() async throws {
        let service = harness.service()
        let post = try await service.publish(ServiceSample.draft(), key: ServiceSample.writeKey("umbrella")).post
        var updates = try await service.updates(in: ServiceSample.cover, matching: AreaPostQuery()).makeAsyncIterator()
        #expect(await updates.next() == .post(post))
        #expect(await updates.next() == .endOfStoredPosts(isComplete: true))

        clock.advance(by: .seconds(5))
        try await service.withdraw([.post(post.id)], key: ServiceSample.writeKey("withdraw"))

        let deletion = AreaPost<Notice>.Deletion(
            author: ServiceSample.person(ServiceSample.alice), targets: [.post(post.id)], date: clock.date
        )
        #expect(await updates.next() == .deletion(deletion))
    }

    @Test("With no relay answering, the end of the stored posts says it's incomplete")
    func noRelayEndsIncomplete() async throws {
        await relay.setReachable(false)
        let service = harness.service()

        var updates = try await service.updates(in: ServiceSample.cover, matching: AreaPostQuery()).makeAsyncIterator()

        #expect(await updates.next() == .endOfStoredPosts(isComplete: false))
    }

    @Test("A read whose consumer stops iterating ends, and closes its subscription on the relays")
    func stoppedReadClosesItsSubscription() async throws {
        _ = try await neighbourPosts("Stored")
        let relays = RelayGroup([relay])
        let service = harness.service(over: relays)

        let reading = Task {
            for await update in try await service.updates(in: ServiceSample.cover, matching: AreaPostQuery()) {
                if case .endOfStoredPosts = update { return }
            }
        }
        try await reading.value

        #expect(relays.subscribed.count == 1)
        #expect(await eventually { relays.unsubscribed == relays.subscribed })
    }

    @Test("A read for no one has nothing to read, and ends")
    func readForNoOneEnds() async throws {
        let service = harness.service()

        var updates = try await service.updates(in: ServiceSample.cover, matching: AreaPostQuery(authors: []))
            .makeAsyncIterator()

        #expect(await updates.next() == .endOfStoredPosts(isComplete: true))
        #expect(await updates.next() == .ended(nil))
        #expect(await updates.next() == nil)
    }

    // MARK: Pages

    @Test("Pages walk back through the stored posts, newest first, without a gap or a repeat")
    func pagesWalkBackWithoutGapsOrRepeats() async throws {
        var published: [AreaPost<Notice>.ID] = []
        for second in 0..<4 {
            for index in 0..<(second == 1 ? 5 : 2) {
                published.append(try await neighbourPosts("Notice \(second).\(index)").id)
            }
            clock.advance(by: .seconds(1))
        }
        let service = harness.service(configuration: .init(relays: [ServiceSample.relayURL], pageSize: 3))

        var read: [AreaPost<Notice>] = []
        var cursor: AreaPost<Notice>.Page.Cursor?
        repeat {
            let page = try await service.page(in: ServiceSample.cover, matching: AreaPostQuery(), after: cursor)
            #expect(page.posts.count <= 3)
            #expect(page.isComplete)
            read += page.posts
            cursor = page.next
        } while cursor != nil

        #expect(read.count == published.count)
        #expect(Set(read.map(\.id)) == Set(published))
        #expect(read.map(\.creationDate) == read.map(\.creationDate).sorted(by: >))
    }

    @Test("A cursor no read of this area gave is malformed")
    func foreignCursorIsMalformed() async throws {
        for index in 0..<3 {
            _ = try await neighbourPosts("Notice \(index)", topics: ["bikes"])
        }
        let service = harness.service(configuration: .init(relays: [ServiceSample.relayURL], pageSize: 1))
        let bikes = try await service.page(
            in: ServiceSample.cover, matching: AreaPostQuery(topics: ["bikes"]), after: nil
        )
        let next = try #require(bikes.next)

        await #expect(throws: AreaPostError.malformed) {
            try await service.page(in: ServiceSample.cover, matching: AreaPostQuery(topics: ["books"]), after: next)
        }
        await #expect(throws: AreaPostError.malformed) {
            try await service.page(
                in: ServiceSample.cover, matching: AreaPostQuery(), after: AreaPost<Notice>.Page.Cursor(rawValue: "x")
            )
        }
    }

    @Test("A page no relay answers is unavailable")
    func pageWithNoRelayIsUnavailable() async throws {
        await relay.setReachable(false)
        let service = harness.service()

        await #expect(throws: AreaPostError.unavailable) {
            try await service.page(in: ServiceSample.cover, matching: AreaPostQuery(), after: nil)
        }
    }

    // MARK: Lookups

    @Test("Posts are found by ID, and at an address its newest version, newest first")
    func postsByIDAndAddress() async throws {
        let service = harness.service()
        let stored = try await service.publish(ServiceSample.draft("Stored"), key: ServiceSample.writeKey("stored"))
            .post
        let draft = ServiceSample.draft("Bicycle", persistence: .replaceable(ServiceSample.key("bicycle")))
        clock.advance(by: .seconds(1))
        _ = try await service.publish(draft, key: ServiceSample.writeKey("first"))
        clock.advance(by: .seconds(1))
        let newest = try await service.publish(draft, key: ServiceSample.writeKey("second")).post
        let address = try #require(newest.address)

        let found = try await service.posts([.post(stored.id), .address(address)])

        #expect(found == [newest, stored])
    }
}
