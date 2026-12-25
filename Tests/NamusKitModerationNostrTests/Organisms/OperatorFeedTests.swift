import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
@testable import NamusKitModerationNostr
import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// An operator feed over a pool of relays the test plays, with an in-memory store and a clock the test moves.
struct FeedHarness {
    let relay: RelayHarness
    let feed: OperatorFeed

    /// A feed of the sample operator's labels in the sample namespace, on the relays at `urls`, the sample relay
    /// alone by default, with people named by `keys`, taking the values of `vocabulary`, reading removals in pages of
    /// `pageSize`, the feed's own by default, keeping what it keeps in `store`, and logging to `log`.
    init(
        relays urls: [URL] = [Samples.relayURL],
        keys: PersonKeys = .npub,
        vocabulary: OperatorFeed.Vocabulary = OperatorFeed.Vocabulary(),
        pageSize: Int? = nil,
        store: any FileStore = InMemoryFileStore(),
        log: Log = .disabled
    ) {
        let relay = RelayHarness(urls: urls)
        self.relay = relay
        let (pool, clock) = (relay.pool, relay.clock)
        let operators: Set<PublicKey> = [Samples.operatorKey.publicKey]
        feed = if let pageSize {
            OperatorFeed(
                pool: pool, operators: operators, namespace: Samples.namespace, keys: keys, vocabulary: vocabulary,
                pageSize: pageSize, store: store, clock: clock, now: { Samples.now }, log: log
            )
        } else {
            OperatorFeed(
                pool: pool, operators: operators, namespace: Samples.namespace, keys: keys, vocabulary: vocabulary,
                store: store, clock: clock, now: { Samples.now }, log: log
            )
        }
    }

    /// The filter of the operator's removals, which the feed always follows: a page of 250, the feed's default.
    static var removals: Filter {
        removals(limit: 250)
    }

    /// The filter of a page of the operator's removals: at most `limit`, from `since` up to `until`.
    static func removals(since: Date? = nil, until: Date? = nil, limit: Int) -> Filter {
        Filter(
            authors: [Samples.operatorKey.publicKey],
            kinds: [.label],
            tags: ["L": [Samples.namespace], "l": ["removed"]],
            since: since,
            until: until,
            limit: limit
        )
    }

    /// The filter of the operator's labels on what `name` tags hold: `values`.
    static func labels(_ name: Filter.TagName, _ values: Set<String>) -> Filter {
        Filter(
            authors: [Samples.operatorKey.publicKey], kinds: [.label], tags: ["L": [Samples.namespace], name: values]
        )
    }

    /// Labels of `values` in `namespace` on `targets`, as `key` signed them `age` seconds before the samples' moment.
    static func label(
        _ values: [String],
        on targets: [LabelEvent.Target],
        namespace: String = Samples.namespace,
        by key: PrivateKey = Samples.operatorKey,
        age: TimeInterval = 60
    ) throws -> Event {
        try LabelEvent(labels: values.map { LabelEvent.Label(namespace: namespace, value: $0) }, targets: targets)
            .unsigned(author: key.publicKey, createdAt: Samples.now.addingTimeInterval(-age))
            .signed(with: key)
    }

    /// The person the samples' `key` is, by the neutral mapping the feed is given.
    static func person(_ key: PrivateKey) -> PersonID {
        guard let person = PersonKeys.npub.person(for: key.publicKey) else {
            preconditionFailure("Every key has an npub")
        }
        return person
    }

    /// A message the seller wrote: its event's ID.
    static func messageID() throws -> Event.ID {
        try UnsignedEvent(author: Samples.seller.publicKey, kind: 14, content: "Is it still for sale?",
                          createdAt: Samples.now).signed(with: Samples.seller).id
    }

    /// A started feed: the relay's socket, and the feed's first request.
    struct Started {
        let socket: ScriptedSocket
        let id: String
        let filters: [Filter]
    }

    /// Starts the relay and the feed, and gives the relay's socket and the feed's first request.
    func started() async throws -> Started {
        let socket = try await relay.open()
        await feed.start()
        let (id, filters) = try await relay.nextRequest(on: socket)
        return Started(socket: socket, id: id, filters: filters)
    }
}

@Suite(.timeLimit(.minutes(1)))
struct OperatorFeedTests {
    @Test("Started, it follows the operator's removals in its namespace")
    func followsRemovals() async throws {
        let harness = FeedHarness()

        let filters = try await harness.started().filters

        #expect(filters == [FeedHarness.removals])
    }

    @Test("What's on screen is followed in one subscription, by its addresses, event IDs and people")
    func followSetsMerged() async throws {
        let harness = FeedHarness()
        let socket = try await harness.started().socket
        let message = try FeedHarness.messageID()
        let seller = FeedHarness.person(Samples.seller)
        let photo = ContentID.sample(String(repeating: "ab", count: 32))

        await harness.feed.follow([
            .item(Samples.contentID(Samples.bicycle), owner: seller),
            .message(Samples.contentID(message), in: .sample("conversation-1"), author: seller),
            try #require(.person(seller)),
            .media(photo, in: Samples.contentID(Samples.lamp), owner: seller)
        ])
        let filters = try await harness.relay.nextRequest(on: socket).filters

        #expect(filters == [
            FeedHarness.removals,
            FeedHarness.labels("a", [Samples.bicycle.tagValue, Samples.lamp.tagValue]),
            FeedHarness.labels("e", [message.hexEncodedString()]),
            FeedHarness.labels("p", [Samples.seller.publicKey.hexEncodedString()])
        ])
    }

    @Test("Following again replaces what was followed: each request has an ID of its own, and closes the one before")
    func followReplaces() async throws {
        let harness = FeedHarness()
        let started = try await harness.started()
        let socket = started.socket

        await harness.feed.follow([.item(Samples.contentID(Samples.bicycle), owner: nil)])
        let bicycle = try await harness.relay.nextRequest(on: socket)
        try #require(bicycle.id != started.id)
        #expect(try await harness.relay.nextClose(on: socket) == started.id)
        await harness.feed.follow([.item(Samples.contentID(Samples.lamp), owner: nil)])
        let (lampID, filters) = try await harness.relay.nextRequest(on: socket)

        #expect(![started.id, bicycle.id].contains(lampID))
        #expect(filters == [FeedHarness.removals, FeedHarness.labels("a", [Samples.lamp.tagValue])])
        #expect(try await harness.relay.nextClose(on: socket) == bicycle.id)
    }

    @Test("A label from a key the app doesn't pin is dropped")
    func nonOperatorsLabelDropped() async throws {
        let harness = FeedHarness()
        let socket = try await harness.started().socket
        let bicycle = ReportSubject.item(Samples.contentID(Samples.bicycle), owner: nil)
        await harness.feed.follow([bicycle])
        let following = try await harness.relay.nextRequest(on: socket)

        socket.answer(following.id, with: [
            try FeedHarness.label(["removed"], on: [.address(Samples.bicycle)], by: Samples.stranger),
            try FeedHarness.label(["warning"], on: [.address(Samples.bicycle)])
        ])

        let feed = harness.feed
        #expect(await eventually { await !feed.labels(for: bicycle).isEmpty })
        #expect(await feed.labels(for: bicycle) == [
            ContentLabel(
                subjectID: Samples.contentID(Samples.bicycle),
                namespace: Samples.namespace,
                value: "warning",
                issuer: FeedHarness.person(Samples.operatorKey),
                issuedDate: Samples.now.addingTimeInterval(-60)
            )
        ])
        #expect(await feed.denyList == DenyList())
    }

    @Test("A value outside removed, held and warning, or a label in another namespace, is ignored")
    func otherValuesIgnored() async throws {
        let harness = FeedHarness()
        let socket = try await harness.started().socket
        let bicycle = ReportSubject.item(Samples.contentID(Samples.bicycle), owner: nil)
        await harness.feed.follow([bicycle])
        let following = try await harness.relay.nextRequest(on: socket)

        socket.answer(following.id, with: [
            try FeedHarness.label(["removed"], on: [.address(Samples.bicycle)], namespace: "other.moderation"),
            try FeedHarness.label(["approved", "held"], on: [.address(Samples.bicycle)], age: 30)
        ])

        let feed = harness.feed
        #expect(await eventually { await !feed.labels(for: bicycle).isEmpty })
        #expect(await feed.labels(for: bicycle).map(\.value) == ["held"])
        #expect(await feed.denyList == DenyList())
    }

    @Test("A removal in another namespace, on an event that names the operator's beside it, is the feed's to refuse")
    func otherNamespaceRefusedByTheFeed() async throws {
        let harness = FeedHarness()
        let started = try await harness.started()
        let bicycle = ReportSubject.item(Samples.contentID(Samples.bicycle), owner: nil)
        await harness.feed.follow([bicycle])
        let following = try await harness.relay.nextRequest(on: started.socket)
        var foreign = LabelEvent(
            labels: [LabelEvent.Label(namespace: "other.moderation", value: "removed")],
            targets: [.address(Samples.bicycle)]
        ).unsigned(author: Samples.operatorKey.publicKey, createdAt: Samples.now.addingTimeInterval(-60))
        foreign.tags.append(Event.Tag("L", [Samples.namespace]))
        let signed = try foreign.signed(with: Samples.operatorKey)
        // The relay's filter of removals matches it: only the feed's own check of the namespace keeps it out.
        #expect(FeedHarness.removals.matches(signed))

        started.socket.answer(following.id, with: [
            signed, try FeedHarness.label(["warning"], on: [.address(Samples.bicycle)], age: 30)
        ])

        let feed = harness.feed
        #expect(await eventually { await !feed.labels(for: bicycle).isEmpty })
        #expect(await feed.labels(for: bicycle).map(\.value) == ["warning"])
        #expect(await feed.denyList == DenyList())
    }

    @Test("A label a key the app doesn't pin signed is dropped by the feed itself, whatever passed it on")
    func strangersLabelDroppedByTheFeed() async throws {
        let feed = FeedHarness().feed
        let bicycle = ReportSubject.item(Samples.contentID(Samples.bicycle), owner: nil)
        await feed.follow([bicycle])

        await feed.take(try FeedHarness.label(["removed"], on: [.address(Samples.bicycle)], by: Samples.stranger))

        #expect(await feed.labels(for: bicycle).isEmpty)
        #expect(await feed.denyList == DenyList())
    }

    @Test("A subject's labels include those on where it sits")
    func labelsOnWhereItSits() async throws {
        let harness = FeedHarness()
        let socket = try await harness.started().socket
        let photo = ReportSubject.media(.sample("photo-1"), in: Samples.contentID(Samples.lamp), owner: nil)
        await harness.feed.follow([photo])
        let following = try await harness.relay.nextRequest(on: socket)

        socket.answer(following.id, with: [try FeedHarness.label(["warning"], on: [.address(Samples.lamp)])])

        let feed = harness.feed
        #expect(await eventually { await !feed.labels(for: photo).isEmpty })
        #expect(await feed.labels(for: photo).map(\.subjectID) == [Samples.contentID(Samples.lamp)])
    }

    @Test("Its issuers are its operators as its labels name them: by the app's mapping, else by their npub")
    func issuersNameTheOperatorsAsTheLabelsDo() async throws {
        let desk = try #require(PersonID(rawValue: "moderation-desk"))
        let operatorKey = Samples.operatorKey.publicKey
        let harness = FeedHarness(keys: PersonKeys(key: { _ in nil }, person: { $0 == operatorKey ? desk : nil }))
        let started = try await harness.started()
        let bicycle = ReportSubject.item(Samples.contentID(Samples.bicycle), owner: nil)
        await harness.feed.follow([bicycle])
        let following = try await harness.relay.nextRequest(on: started.socket)

        started.socket.answer(following.id, with: [
            try FeedHarness.label(["warning"], on: [.address(Samples.bicycle)])
        ])

        let feed = harness.feed
        #expect(await eventually { await !feed.labels(for: bicycle).isEmpty })
        #expect(feed.issuers == [desk])
        #expect(await feed.labels(for: bicycle).map(\.issuer) == [desk])
        #expect(FeedHarness().feed.issuers == [FeedHarness.person(Samples.operatorKey)])
    }

    @Test("When the relays close the subscription, the feed follows again after a wait")
    func followsAgainAfterClosing() async throws {
        let harness = FeedHarness()
        let started = try await harness.started()
        let socket = started.socket

        socket.deliver(.closed(subscriptionID: started.id, reason: RelayReason("error: shutting down")))
        let clock = harness.relay.clock
        #expect(await eventually { !clock.pendingWaits.isEmpty })
        clock.advance(by: clock.pendingWaits.max() ?? .zero)
        let again = try await harness.relay.nextRequest(on: socket).filters

        #expect(again == started.filters)
    }

    @Test("While the relays keep closing the subscription, the wait before asking again grows")
    func waitGrowsWhileTheRelaysKeepClosing() async throws {
        let harness = FeedHarness()
        let started = try await harness.started()
        let socket = started.socket
        let clock = harness.relay.clock
        var waits: [Duration] = []
        var id = started.id

        for _ in 1...3 {
            socket.deliver(.closed(subscriptionID: id, reason: RelayReason("error: shutting down")))
            #expect(await eventually { !clock.pendingWaits.isEmpty })
            let wait = clock.pendingWaits.max() ?? .zero
            waits.append(wait)
            clock.advance(by: wait)
            id = try await harness.relay.nextRequest(on: socket).id
        }

        // The third wait is 20 seconds, less up to half of it for jitter: at least 10, whatever the jitter.
        #expect(waits.last.map { $0 >= .seconds(10) } == true, "\(waits)")
    }
}
