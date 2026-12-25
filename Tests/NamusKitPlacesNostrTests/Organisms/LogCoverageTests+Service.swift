import Foundation
import NamusKitCore
import NamusKitNostr
import NamusKitPlaces
import NamusKitPlacesNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// What an area post service logs under "places-nostr.posts", and the transport that sends its posts under
/// "nostr.transport": counts and codes, with write keys and post IDs redacted. Never a post's body, cells, topics,
/// labels or author, a key, an address, a relay's URL or its words: every one of them names "alice" or "bob", or is
/// a cell the tests file posts in, and no message may show them.
extension LogCoverageTests {
    /// The category the service writes under.
    static let posts = "places-nostr.posts"
    /// The cells the tests file posts in, and read.
    static let cells = ["u4p", "u4pr", "u4pru", "u4pruy", "u5p"]
    /// Alice's notice, about a topic and with a label that name her.
    static let alicesNotice = ServiceSample.draft(
        "alice's blue umbrella", topics: ["alice-lost"], labels: ["alice-free"]
    )
    /// The answer that means the app's relay holds a post for review, and words of it that name alice.
    static let heldForReview = RelayReason.Pattern(code: .restricted, wordsStartingWith: "held")

    /// A write key that names alice, which only its token may show.
    static func write(_ text: String) -> AreaPost<Notice>.WriteKey {
        ServiceSample.writeKey("alice-\(text)")
    }

    /// The token a write key is written as.
    func token(_ key: AreaPost<Notice>.WriteKey) -> String {
        token(key.rawValue)
    }

    /// What no entry may show: the people's names, their keys and their npubs, the cells, the relays' URLs, and the
    /// IDs of every event `relays` were sent.
    func personal(sentTo relays: [InMemoryRelay]) async -> [String] {
        var texts = ["alice", "bob", "example.", "wss:"] + Self.cells
        for key in [ServiceSample.alice, ServiceSample.bob] {
            texts += [key.publicKey.hexEncodedString(), ServiceSample.person(key).rawValue]
        }
        for relay in relays {
            texts += await relay.receivedEvents.map { $0.id.hexEncodedString() }
        }
        return texts
    }

    // MARK: Publishing

    @Test func aServiceLogsWhatComesOfEachPublish() async throws {
        let harness = ServiceHarness()
        let mirror = InMemoryRelay(url: ServiceSample.mirrorURL, now: { [clock = harness.clock] in clock.date })
        let configuration = NostrAreaPostService<NoticeCodec>.Configuration(
            relays: [ServiceSample.relayURL], mirrors: [ServiceSample.mirrorURL], heldAnswer: Self.heldForReview
        )
        let service = harness.service(over: RelayGroup([harness.relay, mirror]), configuration: configuration, log: log)

        let posted = try await service.publish(Self.alicesNotice, key: Self.write("umbrella")).post
        _ = try await service.publish(Self.alicesNotice, key: Self.write("umbrella"))
        // Each write after the first is dated a second later, so it's a new event, not a copy the relay holds.
        harness.clock.advance(by: .seconds(1))
        await harness.relay.setPolicy { _ in RelayReason("restricted: held while alice's notice is read") }
        let held = try await service.publish(Self.alicesNotice, key: Self.write("held")).post
        harness.clock.advance(by: .seconds(1))
        await harness.relay.setPolicy { _ in RelayReason("blocked: alice posts too often") }
        await #expect(throws: AreaPostError.refused) {
            try await service.publish(Self.alicesNotice, key: Self.write("refused"))
        }
        await #expect(throws: AreaPostError.invalid(field: "content")) {
            try await service.publish(ServiceSample.draft("", topics: ["alice-lost"]), key: Self.write("empty"))
        }

        let post = token(posted.id.rawValue)
        expectEntry(.debug, "nostr.transport", "Made event \(post) for item \(token(Self.write("umbrella")))")
        expectEntry(.info, Self.posts, "1 of 1 mirror(s) took post \(post)")
        expectEntry(.info, Self.posts, "Posted \(post)")
        expectEntry(.debug, Self.posts, "Write \(token(Self.write("umbrella"))) is answered already")
        expectEntry(.info, Self.posts, "Posted \(token(held.id.rawValue)), held for review")
        expectEntry(
            .warning,
            Self.posts,
            "The relays didn't take write \(token(Self.write("refused"))): refused (blocked), AreaPostError.refused"
        )
        expectEntry(
            .warning,
            Self.posts,
            "Write \(token(Self.write("empty"))) isn't a post the feed takes: AreaPostError.invalid"
        )
        expectNothingPersonal(hiding: await personal(sentTo: [harness.relay, mirror]))
    }

    @Test func aServiceLogsWhatStopsAPublishBeforeItsSent() async throws {
        let harness = ServiceHarness()
        let refusing = harness.service(signing: .single(FakeSigner(ServiceSample.alice, answers: [.refusal])), log: log)
        let strangers = PersonKeys(key: { _ in nil }, person: { _ in nil })
        let knowingNoOne = harness.service(mapping: AreaEventMapping(codec: NoticeCodec(), people: strangers), log: log)
        let noCellKey = AreaSigning.perCell(length: 5) { _ throws(SignerError) -> any NostrSigner in
            throw .unavailable
        }
        let withoutSigner = harness.service(signing: noCellKey, log: log)

        await #expect(throws: AreaPostError.unauthorized) {
            try await refusing.publish(Self.alicesNotice, key: Self.write("refused"))
        }
        await #expect(throws: AreaPostError.unauthorized) {
            try await knowingNoOne.publish(Self.alicesNotice, key: Self.write("stranger"))
        }
        await #expect(throws: AreaPostError.unavailable) {
            try await withoutSigner.publish(Self.alicesNotice, key: Self.write("unsigned"))
        }

        let refused = token(Self.write("refused"))
        expectEntry(.warning, "nostr.transport", "Couldn't make the event for item \(refused): SignerError.refused")
        expectEntry(.warning, Self.posts, "Write \(refused) wasn't sent: AreaPostError.unauthorized")
        expectEntry(
            .error,
            Self.posts,
            "The signer's key is no one the app knows, so write \(token(Self.write("stranger"))) isn't posted"
        )
        expectEntry(.warning, Self.posts, "No signer for the post: AreaPostError.unavailable")
        expectNothingPersonal(hiding: await personal(sentTo: [harness.relay]))
    }

    @Test func aServiceLogsAWriteSentAgainWhileTheFirstIsSent() async throws {
        let harness = ServiceHarness()
        let signer = FakeSigner(ServiceSample.alice, delay: .seconds(1), clock: harness.clock)
        let service = harness.service(signing: .single(signer), log: log)

        async let first = service.publish(Self.alicesNotice, key: Self.write("umbrella"))
        async let second = service.publish(Self.alicesNotice, key: Self.write("umbrella"))
        await harness.clock.waitForSleepers(count: 1)
        await sink.waitForEntry { $0.message.hasSuffix("is being sent already") }
        harness.clock.advance(by: .seconds(1))
        #expect(try await first == second)

        expectEntry(.debug, Self.posts, "Write \(token(Self.write("umbrella"))) is being sent already")
        expectNothingPersonal(hiding: await personal(sentTo: [harness.relay]))
    }

    // MARK: Withdrawing

    @Test func aServiceLogsWhatComesOfEachWithdrawal() async throws {
        let harness = ServiceHarness()
        let service = harness.service(log: log)
        let notice = try await service.publish(Self.alicesNotice, key: Self.write("umbrella")).post
        let bicycle = ServiceSample.draft("bob's bicycle", persistence: .replaceable(ServiceSample.key("bob-bicycle")))
        let bob = harness.service(signedBy: ServiceSample.bob)
        let theirs = try await bob.publish(bicycle, key: Self.write("bob")).post
        let message = ServiceSample.draft("alice is near the station", persistence: .ephemeral)
        let ephemeral = try await service.publish(message, key: Self.write("message")).post

        try await service.withdraw([.post(notice.id), .address(try #require(theirs.address))], key: Self.write("both"))
        try await service.withdraw([.post(notice.id)], key: Self.write("both"))
        await #expect(throws: AreaPostError.unsupported) {
            try await service.withdraw([.post(ephemeral.id)], key: Self.write("ephemeral"))
        }

        expectEntry(.info, Self.posts, "Withdrew 1 of 2 post(s) in 1 deletion(s)")
        expectEntry(.debug, Self.posts, "Write \(token(Self.write("both"))) is answered already")
        expectEntry(
            .warning,
            Self.posts,
            "Write \(token(Self.write("ephemeral"))) names an ephemeral post, which can't be withdrawn"
        )
        expectNothingPersonal(hiding: await personal(sentTo: [harness.relay]))
    }

    @Test func aServiceLogsWhatStopsAWithdrawal() async throws {
        let harness = ServiceHarness()
        let signer = FakeSigner(ServiceSample.alice, answers: [.correct, .refusal])
        let service = harness.service(signing: .single(signer), log: log)
        let notice = try await service.publish(Self.alicesNotice, key: Self.write("umbrella")).post
        let ephemeralOnly = NoticeCodec(
            kinds: [NoticeCodec.ephemeral], kindsByPersistence: ["ephemeral": NoticeCodec.ephemeral]
        )
        let keepingNothing = harness.service(mapping: AreaEventMapping(codec: ephemeralOnly), log: log)

        await #expect(throws: AreaPostError.unauthorized) {
            try await service.withdraw([.post(notice.id)], key: Self.write("unsigned"))
        }
        await harness.relay.setPolicy { event in
            event.kind == .deletion ? RelayReason("blocked: alice may not delete") : nil
        }
        await #expect(throws: AreaPostError.refused) {
            try await service.withdraw([.post(notice.id)], key: Self.write("refused"))
        }
        let unrecorded = try #require(AreaPost<Notice>.ID(rawValue: String(repeating: "ab", count: 32)))
        await #expect(throws: AreaPostError.unsupported) {
            try await keepingNothing.withdraw([.post(unrecorded)], key: Self.write("kindless"))
        }

        expectEntry(
            .warning,
            Self.posts,
            "Write \(token(Self.write("unsigned")))'s deletion wasn't sent: AreaPostError.unauthorized"
        )
        expectEntry(
            .warning,
            Self.posts,
            "The relays didn't take write \(token(Self.write("refused"))): refused (blocked), AreaPostError.refused"
        )
        expectEntry(
            .error,
            Self.posts,
            "Write \(token(Self.write("kindless")))'s deletion can't be made: NostrError.invalidDeletion"
        )
        expectNothingPersonal(hiding: await personal(sentTo: [harness.relay]))
    }

    @Test func aServiceLogsAWithdrawalARelayMayTakeLater() async throws {
        let harness = ServiceHarness()
        let mirror = InMemoryRelay(url: ServiceSample.mirrorURL, now: { [clock = harness.clock] in clock.date })
        let configuration = NostrAreaPostService<NoticeCodec>.Configuration(
            relays: [ServiceSample.relayURL], mirrors: [ServiceSample.mirrorURL]
        )
        let service = harness.service(over: RelayGroup([harness.relay, mirror]), configuration: configuration, log: log)
        let notice = try await service.publish(Self.alicesNotice, key: Self.write("umbrella")).post
        await mirror.setPolicy { event in event.kind == .deletion ? RelayReason("error: alice's disk is full") : nil }

        await #expect(throws: AreaPostError.copiesPending) {
            try await service.withdraw([.post(notice.id)], key: Self.write("withdraw"))
        }
        await mirror.setPolicy { _ in nil }
        try await service.withdraw([.post(notice.id)], key: Self.write("withdraw"))

        let withdrawal = token(Self.write("withdraw"))
        expectEntry(
            .warning,
            Self.posts,
            "1 relay(s) may take write \(withdrawal)'s deletion when it's sent again: AreaPostError.copiesPending"
        )
        expectEntry(.info, Self.posts, "1 of 1 relay(s) answered write \(withdrawal)'s deletion sent again")
        expectNothingPersonal(hiding: await personal(sentTo: [harness.relay, mirror]))
    }

    // MARK: Where each post went

    @Test func aServiceLogsWhatFailsWhereItKeepsWhereEachPostWent() async throws {
        let store = FaultInjectingFileStore()
        let harness = ServiceHarness(store: store)
        let service = harness.service(log: log)
        store.fail([.save], with: CoreError.outOfSpace)
        let notice = try await service.publish(Self.alicesNotice, key: Self.write("umbrella")).post
        store.fail([.load], with: CoreError.deviceLocked)
        await #expect(throws: AreaPostError.unavailable) {
            try await service.withdraw([.post(notice.id)], key: Self.write("withdraw"))
        }
        store.stopFailing()
        var registry = Registry()
        service.register(into: &registry)
        let wipe = DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore())
        store.fail([.remove], with: CoreError.permissionDenied)
        _ = await wipe.run()
        store.stopFailing()
        _ = await wipe.run()

        expectEntry(.warning, Self.posts, "Couldn't keep where a post went: CoreError.outOfSpace")
        expectEntry(.warning, Self.posts, "Couldn't read where a post went: CoreError.deviceLocked")
        expectEntry(.error, Self.posts, "Couldn't erase where each post went: CoreError.permissionDenied")
        expectEntry(.notice, Self.posts, "Erased where each post went")
        expectNothingPersonal(hiding: await personal(sentTo: [harness.relay]))
    }

    // MARK: Reading

    @Test func aServiceLogsItsReadsByCounts() async throws {
        let harness = ServiceHarness()
        try await Self.publishUnreadable(to: harness.relay, at: harness.clock.date)
        harness.clock.advance(by: .seconds(1))
        let service = harness.service(log: log)
        let notice = try await service.publish(Self.alicesNotice, key: Self.write("umbrella")).post

        do {
            var updates = try await service.updates(in: ServiceSample.cover, matching: AreaPostQuery())
                .makeAsyncIterator()
            #expect(await updates.next() == .post(notice))
            #expect(await updates.next() == .endOfStoredPosts(isComplete: true))
        }
        await sink.waitForEntry { $0.message.hasPrefix("A read ended") }
        var nobody = try await service.updates(in: ServiceSample.cover, matching: AreaPostQuery(authors: []))
            .makeAsyncIterator()
        #expect(await nobody.next() == .endOfStoredPosts(isComplete: true))
        _ = try await service.page(in: ServiceSample.cover, matching: AreaPostQuery(), after: nil)
        #expect(try await service.page(in: ServiceSample.cover, matching: AreaPostQuery(authors: []), after: nil)
            .posts.isEmpty)
        #expect(try await service.posts([.post(notice.id)]) == [notice])
        let notAnEvent = try #require(AreaPost<Notice>.ID(rawValue: "alice's notice"))
        #expect(try await service.posts([.post(notAnEvent)]).isEmpty)

        expectEntry(.info, Self.posts, "Reading an area with 1 filter(s)")
        expectEntry(.debug, Self.posts, "The stored posts end (complete: true); 2 event(s) skipped")
        expectEntry(.debug, Self.posts, "A read ended; 2 event(s) skipped")
        expectEntry(.debug, Self.posts, "A read that asks for no one or no kind")
        expectEntry(.debug, Self.posts, "Read a page of 1 of 3 event(s)")
        expectEntry(.debug, Self.posts, "A page that asks for no one or no kind")
        expectEntry(.debug, Self.posts, "Read 1 post(s) of 1 asked for")
        expectEntry(.debug, Self.posts, "Read 0 post(s) of 1 asked for")
        expectNothingPersonal(hiding: await personal(sentTo: [harness.relay]))
    }

    @Test func aServiceLogsThePagesItCantRead() async throws {
        let harness = ServiceHarness()
        try await Self.publishUnreadable(to: harness.relay, at: harness.clock.date)
        let service = harness.service(configuration: .init(relays: [ServiceSample.relayURL], pageSize: 1), log: log)
        let first = try await service.page(in: ServiceSample.cover, matching: AreaPostQuery(), after: nil)
        let next = try #require(first.next)
        let unread = try #require(AreaPost<Notice>.Page.Cursor(rawValue: "alice-cursor"))

        await #expect(throws: AreaPostError.malformed) {
            let lost = AreaPostQuery(topics: ["alice-lost"])
            return try await service.page(in: ServiceSample.cover, matching: lost, after: next)
        }
        await #expect(throws: AreaPostError.malformed) {
            try await service.page(in: ServiceSample.cover, matching: AreaPostQuery(), after: unread)
        }
        await harness.relay.setReachable(false)
        await #expect(throws: AreaPostError.unavailable) {
            try await service.page(in: ServiceSample.cover, matching: AreaPostQuery(), after: nil)
        }
        var updates = try await service.updates(in: ServiceSample.cover, matching: AreaPostQuery()).makeAsyncIterator()
        #expect(await updates.next() == .endOfStoredPosts(isComplete: false))

        #expect(entries(saying: "A page's cursor isn't one a read of this area gave").count == 2)
        expectEntry(.warning, Self.posts, "A page's cursor isn't one a read of this area gave")
        expectEntry(.warning, Self.posts, "No relay gave a page: NostrError.noRelayAnswered")
        expectEntry(.debug, Self.posts, "The stored posts end (complete: false); 0 event(s) skipped")
        expectNothingPersonal(hiding: await personal(sentTo: [harness.relay]))
    }

    @Test func aServiceLogsARelayThatClosesARead() async throws {
        let harness = ServiceHarness()
        let server = ScriptedServer()
        let relay = Relay(
            url: ServiceSample.relayURL, connector: server, networkMonitor: nil,
            configuration: Relay.Configuration(connection: WebSocketConnection.Configuration(pingInterval: nil)),
            clock: harness.clock, now: { [clock = harness.clock] in clock.date }
        )
        let pool = RelayPool(relays: [relay], clock: harness.clock, now: { [clock = harness.clock] in clock.date })
        await pool.start()
        let socket = try await server.nextSocket()
        socket.accept()
        for await state in relay.stateUpdates() where state == .open {
            break
        }
        let service = harness.service(over: pool, log: log)

        var updates = try await service.updates(in: ServiceSample.cover, matching: AreaPostQuery()).makeAsyncIterator()
        guard case .text(let sent) = try await socket.nextSentMessage(),
              case .request(let id, _) = try ClientMessage(parsing: sent) else {
            Issue.record("The relay wasn't asked for the read")
            return
        }
        let refusal = RelayReason("restricted: alice's street is private")
        socket.deliver(.text(RelayMessage.closed(subscriptionID: id, reason: refusal).encoded()))
        #expect(await updates.next() == .endOfStoredPosts(isComplete: false))
        await pool.stop()

        expectEntry(.notice, Self.posts, "A relay closed a read: restricted")
        expectEntry(.debug, Self.posts, "The stored posts end (complete: false); 0 event(s) skipped")
        expectNothingPersonal(hiding: await personal(sentTo: []))
    }

    /// Publishes to `relay`, dated `date`, two events of bob's filed in the cover that no read takes as posts: one
    /// whose cells aren't one chain, and one with no notice.
    static func publishUnreadable(to relay: InMemoryRelay, at date: Date) async throws {
        let unreadable: [(content: String, cells: [String])] = [
            ("bob's broken chain", ["u5p", "u4pr"]), ("", ["u4p", "u4pr"])
        ]
        for (content, cells) in unreadable {
            let unsigned = UnsignedEvent(
                author: ServiceSample.bob.publicKey, kind: NoticeCodec.stored,
                tags: cells.map { Event.Tag("g", [$0]) }, content: content, createdAt: date
            )
            _ = await relay.publish(try await unsigned.signed(by: FakeSigner(ServiceSample.bob)), plan: PublishPlan())
        }
    }
}
