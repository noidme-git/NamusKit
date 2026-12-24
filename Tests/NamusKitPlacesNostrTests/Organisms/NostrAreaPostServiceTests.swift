import Foundation
import NamusKitCore
import NamusKitNostr
import NamusKitPlaces
import NamusKitPlacesNostr
import NamusKitTesting
import Synchronization
import Testing

/// Area posts over relays: the area post service's contract, kept on an in-memory relay with a test signer, and what
/// the relays' answers to a publish mean.
@Suite("Area posts over Nostr keep the area post service's contract", .timeLimit(.minutes(1)))
struct NostrAreaPostServiceTests {
    let harness = ServiceHarness()
    var clock: ManualClock { harness.clock }
    var relay: InMemoryRelay { harness.relay }

    // MARK: The contract

    @Test("The author is the signer: a post is by its key, and a withdrawal takes down only its own posts")
    func authorIsTheSigner() async throws {
        let theirs = try await harness.service(signedBy: ServiceSample.bob)
            .publish(ServiceSample.draft("Theirs"), key: ServiceSample.writeKey("theirs")).post
        let service = harness.service()
        let mine = try await service.publish(ServiceSample.draft("Mine"), key: ServiceSample.writeKey("mine")).post

        #expect(mine.author == ServiceSample.person(ServiceSample.alice))
        #expect(await relay.storedEvents.map(\.author).contains(ServiceSample.alice.publicKey))

        try await service.withdraw([.post(theirs.id), .post(mine.id)], key: ServiceSample.writeKey("withdraw"))
        let posts = await relay.storedEvents.filter { $0.kind != .deletion }
        #expect(posts.map { $0.id.hexEncodedString() } == [theirs.id.rawValue])
    }

    @Test("An ephemeral post goes to the reads open as it's published, and no page, later read or lookup finds it")
    func ephemeralNeverStored() async throws {
        let service = harness.service()
        var updates = try await service.updates(in: ServiceSample.cover, matching: AreaPostQuery()).makeAsyncIterator()
        #expect(await updates.next() == .endOfStoredPosts(isComplete: true))

        let draft = ServiceSample.draft("Anyone near the station?", persistence: .ephemeral)
        let message = try #require(try await service.publish(draft, key: ServiceSample.writeKey("message")).posted)

        #expect(await updates.next() == .post(message))
        #expect(await relay.storedEvents.isEmpty)
        #expect(try await service.page(in: ServiceSample.cover, matching: AreaPostQuery(), after: nil).posts.isEmpty)
        #expect(try await service.posts([.post(message.id)]).isEmpty)
    }

    @Test("Withdrawing an ephemeral post is unsupported, and sends nothing and keeps no answer for the key")
    func withdrawingEphemeralIsUnsupported() async throws {
        let service = harness.service()
        let draft = ServiceSample.draft("Anyone near the station?", persistence: .ephemeral)
        let message = try await service.publish(draft, key: ServiceSample.writeKey("message")).post
        let key = ServiceSample.writeKey("withdraw")

        await #expect(throws: AreaPostError.unsupported) {
            try await service.withdraw([.post(message.id)], key: key)
        }
        #expect(await relay.receivedEvents.count == 1, "No deletion was sent")

        let stored = try await service.publish(ServiceSample.draft("Stored"), key: ServiceSample.writeKey("stored"))
            .post
        try await service.withdraw([.post(stored.id)], key: key)
        #expect(await relay.storedEvents.map(\.kind) == [.deletion], "The key had no answer, so it withdrew this time")
    }

    @Test("An expired post is never served, by a read, a page or a lookup, even by a relay that still sends it")
    func expiredNeverServed() async throws {
        // The relay's clock stands still, so it serves the post after it has expired at the service's.
        let relay = InMemoryRelay(url: ServiceSample.relayURL, now: { [start = clock.date] in start })
        let service = harness.service(over: relay)
        let draft = ServiceSample.draft(expiringAt: clock.date.addingTimeInterval(60))
        let post = try await service.publish(draft, key: ServiceSample.writeKey("expiring")).post
        #expect(try await service.posts([.post(post.id)]) == [post])

        clock.advance(by: .seconds(60))

        #expect(await relay.storedEvents.count == 1)
        #expect(try await service.posts([.post(post.id)]).isEmpty)
        #expect(try await service.page(in: ServiceSample.cover, matching: AreaPostQuery(), after: nil).posts.isEmpty)
        var updates = try await service.updates(in: ServiceSample.cover, matching: AreaPostQuery()).makeAsyncIterator()
        #expect(await updates.next() == .endOfStoredPosts(isComplete: true))
    }

    @Test("A withdrawn address serves nothing dated up to the withdrawal, and a version published later comes back")
    func withdrawnAddressComesBackWhenPublishedAgain() async throws {
        let service = harness.service()
        let draft = ServiceSample.draft("Bicycle", persistence: .replaceable(ServiceSample.key("bicycle")))
        let first = try await service.publish(draft, key: ServiceSample.writeKey("first")).post
        clock.advance(by: .seconds(60))
        let second = try await service.publish(draft, key: ServiceSample.writeKey("second")).post
        let address = try #require(second.address)
        #expect(first.address == address)

        try await service.withdraw([.address(address)], key: ServiceSample.writeKey("withdraw"))
        #expect(try await service.posts([.address(address)]).isEmpty)

        clock.advance(by: .seconds(60))
        let third = try await service.publish(draft, key: ServiceSample.writeKey("third")).post
        #expect(third.address == address)
        #expect(try await service.posts([.address(address)]) == [third])
    }

    @Test("A write is answered once for its key: sent again, it gets the first answer and posts nothing more")
    func sameKeyGetsTheFirstAnswer() async throws {
        let service = harness.service()
        let key = ServiceSample.writeKey("umbrella")
        let first = try await service.publish(ServiceSample.draft(), key: key)
        clock.advance(by: .seconds(5))

        #expect(try await service.publish(ServiceSample.draft(), key: key) == first)
        #expect(await relay.receivedEvents.count == 1)

        try await service.withdraw([.post(first.post.id)], key: ServiceSample.writeKey("withdraw"))
        try await service.withdraw([.post(first.post.id)], key: ServiceSample.writeKey("withdraw"))
        #expect(await relay.receivedEvents.count == 2, "One deletion")
    }

    @Test("A write sent again with its key while the first is still signing waits for it, and gets its answer")
    func sameKeyWhileInFlightWaitsForTheFirst() async throws {
        let signer = FakeSigner(ServiceSample.alice, delay: .seconds(1), clock: clock)
        let service = harness.service(signing: .single(signer))
        let key = ServiceSample.writeKey("umbrella")

        async let first = service.publish(ServiceSample.draft(), key: key)
        async let second = service.publish(ServiceSample.draft(), key: key)
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(1))

        #expect(try await first == second)
        #expect(signer.requests.count == 1, "The event was made and signed once")
        #expect(await relay.receivedEvents.count == 1)
    }

    @Test("A post the relays took is answered, though the app stops knowing its author while it's sent")
    func takenPostIsAnswered() async throws {
        let directory = ForgetfulDirectory()
        let service = harness.service(mapping: AreaEventMapping(codec: NoticeCodec(), people: directory.keys))

        let post = try await service.publish(ServiceSample.draft(), key: ServiceSample.writeKey("umbrella")).post

        #expect(post.author == ServiceSample.person(ServiceSample.alice))
        #expect(post.body == Notice(text: "Found: a blue umbrella"))
        #expect(await relay.storedEvents.map { $0.id.hexEncodedString() } == [post.id.rawValue])
    }

    @Test(
        "A write that throws leaves its key without an answer: sent again, the same event goes, and posts once",
        arguments: ["auth-required: log in first", "rate-limited: slow down", "error: try later"]
    )
    func failedWriteSendsTheSameEventAgain(refusal: String) async throws {
        let service = harness.service()
        let key = ServiceSample.writeKey("umbrella")
        await relay.setReachable(false)
        await #expect(throws: AreaPostError.unavailable) {
            try await service.publish(ServiceSample.draft(), key: key)
        }
        await relay.setReachable(true)
        await relay.setPolicy { _ in RelayReason(refusal) }
        await #expect(throws: AreaPostError.self) {
            try await service.publish(ServiceSample.draft(), key: key)
        }
        await relay.setPolicy { _ in nil }
        clock.advance(by: .seconds(30))

        let post = try await service.publish(ServiceSample.draft(), key: key).post

        #expect(Set(await relay.receivedEvents.map(\.id)).count == 1, "Every try sent the same event")
        #expect(await relay.storedEvents.map { $0.id.hexEncodedString() } == [post.id.rawValue])
    }

    // MARK: Publishing

    @Test("A published post is the event the relay keeps, read back: its scope's chain, topics, labels and expiry")
    func publishedPostIsTheEventKept() async throws {
        let service = harness.service()
        let expiry = clock.date.addingTimeInterval(3_600)
        let draft = ServiceSample.draft(topics: ["found"], labels: ["free"], expiringAt: expiry)

        let post = try #require(try await service.publish(draft, key: ServiceSample.writeKey("umbrella")).posted)

        let event = try #require(await relay.storedEvents.first)
        #expect(post.id.rawValue == event.id.hexEncodedString())
        #expect(post.scope == draft.scope)
        #expect(post.topics == ["found"])
        #expect(post.labels == ["free"])
        #expect(post.expirationDate == expiry)
        #expect(post.creationDate == clock.date)
        #expect(event.tags(named: "g").compactMap(\.value) == ["u4p", "u4pr", "u4pru", "u4pruy"])
    }

    @Test("A post the app's relay holds for review comes back held, and a repeat of its key gets that answer")
    func heldComesBackHeld() async throws {
        await relay.setPolicy { _ in RelayReason("restricted: held for review") }
        let service = harness.service(
            configuration: .init(relays: [ServiceSample.relayURL], heldAnswer: ServiceSample.held)
        )
        let key = ServiceSample.writeKey("umbrella")

        let publication = try await service.publish(ServiceSample.draft(), key: key)

        guard case .held(let post) = publication else {
            Issue.record("Expected held, got \(publication)")
            return
        }
        #expect(post.body == Notice(text: "Found: a blue umbrella"))
        #expect(try await service.publish(ServiceSample.draft(), key: key) == publication)
        #expect(await relay.receivedEvents.count == 1)
    }

    @Test(
        "A refusal means what its rule and code say",
        arguments: [
            ("blocked: too many posts [quota.active]", AreaPostError.limitReached),
            ("rate-limited: slow down [quota.new-per-day]", .limitReached),
            ("invalid: phone numbers aren't allowed [content.phone@content]", .invalid(field: "content")),
            ("blocked: phone numbers aren't allowed [content.phone@content]", .invalid(field: "content")),
            ("invalid: bad tag", .invalid(field: nil)),
            ("restricted: members only", .refused),
            ("blocked: spam", .refused),
            ("pow: difficulty 30", .refused),
            ("auth-required: log in first", .unauthorized),
            ("rate-limited: slow down [rate.network retry=3]", .rateLimited(retryAfter: .seconds(3))),
            ("rate-limited: slow down", .rateLimited(retryAfter: nil)),
            ("error: the database is down", .unavailable)
        ]
    )
    func refusalMapsThroughItsRule(message: String, expected: AreaPostError) async throws {
        await relay.setPolicy { _ in RelayReason(message) }
        let service = harness.service()

        await #expect(throws: expected) {
            try await service.publish(ServiceSample.draft(), key: ServiceSample.writeKey("umbrella"))
        }
    }

    @Test("No relay to reach is unavailable")
    func noRelayIsUnavailable() async throws {
        await relay.setReachable(false)
        let service = harness.service()

        await #expect(throws: AreaPostError.unavailable) {
            try await service.publish(ServiceSample.draft(), key: ServiceSample.writeKey("umbrella"))
        }
    }

    @Test("A signer that says no leaves the post unposted, as unauthorized")
    func signerRefusalIsUnauthorized() async throws {
        let signer = FakeSigner(ServiceSample.alice, answers: [.refusal])
        let service = harness.service(signing: .single(signer))

        await #expect(throws: AreaPostError.unauthorized) {
            try await service.publish(ServiceSample.draft(), key: ServiceSample.writeKey("umbrella"))
        }
        #expect(await relay.receivedEvents.isEmpty)
    }

    @Test("A post signed for each cell is by its cell's key, and withdrawn by it after a relaunch")
    func perCellSigningUsesTheCellsKey() async throws {
        let signing = AreaSigning.perCell(length: 5) { cell in
            FakeSigner(PrivateKey(testSeed: "alice/\(cell.rawValue)"))
        }
        let post = try await harness.service(signing: signing)
            .publish(ServiceSample.draft(), key: ServiceSample.writeKey("umbrella")).post
        let cellKey = PrivateKey(testSeed: "alice/u4pru").publicKey
        #expect(post.author == PersonKeys.npub.person(for: cellKey))

        try await harness.service(signing: signing).withdraw([.post(post.id)], key: ServiceSample.writeKey("withdraw"))

        #expect(await relay.storedEvents.map(\.kind) == [.deletion])
        #expect(await relay.storedEvents.first?.author == cellKey)
    }

    @Test("A relay that asks for proof of work gets the post mined to it")
    func proofOfWorkMet() async throws {
        await relay.setPolicy { event in
            ProofOfWork.credit(of: event) >= 8 ? nil : RelayReason("pow: difficulty 8")
        }
        let work = ProofOfWork(targetBits: 8)
        let service = harness.service(configuration: .init(relays: [ServiceSample.relayURL], proofOfWork: work))

        let post = try await service.publish(ServiceSample.draft(), key: ServiceSample.writeKey("umbrella")).post

        let event = try #require(await relay.storedEvents.first)
        #expect(post.id.rawValue == event.id.hexEncodedString())
        #expect(ProofOfWork.credit(of: event) >= 8)
    }
}

/// The people an app knows, by their keys as the neutral mapping has them, until its first answer: then it knows no
/// one, as an app's directory can change while a post is sent.
private final class ForgetfulDirectory: Sendable {
    private let hasAnswered = Mutex(false)

    /// The directory as a mapping of people to keys.
    var keys: PersonKeys {
        PersonKeys(key: { _ in nil }, person: { [self] key in
            hasAnswered.withLock { hasAnswered in
                defer { hasAnswered = true }
                return hasAnswered ? nil : PersonKeys.npub.person(for: key)
            }
        })
    }
}
