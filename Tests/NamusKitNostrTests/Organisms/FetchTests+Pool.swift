import Foundation
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// Paged fetches through a ``RelayPool``, each relay on a scripted server the test plays: the requests a page sends,
/// and pages from relays that each hold some events, send more than a limit asks, or close the request.
extension FetchTests {
    /// How a scripted relay answers a request.
    enum Answering: Sendable {
        /// With its stored events that match, each filter's limit kept, then their end.
        case asStored
        /// With every stored event that matches, whatever the limits, then their end.
        case ignoringLimits
        /// With CLOSED.
        case closing
    }

    /// A pool of a relay on a scripted server for each of `urls`, started, once each relay is open, with its socket.
    static func openPool(_ urls: [URL] = [relayURL]) async throws -> (pool: RelayPool, sockets: [ScriptedSocket]) {
        let harnesses = urls.map { RelayHarness(url: $0) }
        let pool = RelayPool(relays: harnesses.map(\.relay), clock: ManualClock(), now: { fixedNow })
        await pool.start()
        var sockets: [ScriptedSocket] = []
        for harness in harnesses {
            let socket = try await harness.server.nextSocket()
            socket.accept()
            await harness.relay.waitUntil { $0 == .open }
            sockets.append(socket)
        }
        return (pool, sockets)
    }

    /// Answers each request on `socket` as `answering` says, from `store`'s events, until the socket closes or the
    /// task is cancelled.
    static func serve(_ socket: ScriptedSocket, from store: InMemoryRelay, _ answering: Answering = .asStored) async {
        while let message = try? await socket.nextClientMessage() {
            guard case .request(let id, var filters) = message else { continue }
            if answering == .closing {
                socket.deliver(.closed(subscriptionID: id, reason: RelayReason("error: shutting down")))
                continue
            }
            if answering == .ignoringLimits {
                filters = filters.map { filter in
                    var unlimited = filter
                    unlimited.limit = nil
                    return unlimited
                }
            }
            for event in await storedEvents(of: store, matching: filters) {
                socket.deliver(.event(subscriptionID: id, event))
            }
            socket.deliver(.endOfStoredEvents(subscriptionID: id))
        }
    }

    /// The stored events `store` sends a subscription to `filters`, before their end.
    static func storedEvents(of store: InMemoryRelay, matching filters: [Filter]) async -> [Event] {
        guard let subscription = try? await store.subscribe(to: filters) else { return [] }
        var events: [Event] = []
        for await update in subscription {
            guard case .event(let event, _) = update else { break }
            events.append(event)
        }
        await store.unsubscribe(subscription)
        return events
    }

    /// Answers the next request on `socket` with `events`, in the order relays send stored events, then their end,
    /// and returns once the pool has read them all, which its CLOSE shows.
    static func answer(_ socket: ScriptedSocket, with events: [Event]) async throws {
        guard case .request(let id, _) = try await socket.nextClientMessage() else {
            Issue.record("The pool sent no request")
            return
        }
        for event in inStoredOrder(events) {
            socket.deliver(.event(subscriptionID: id, event))
        }
        socket.deliver(.endOfStoredEvents(subscriptionID: id))
        #expect(try await socket.nextClientMessage() == .close(subscriptionID: id))
    }

    /// Starts a fetch on `pool`, has the first relay answer it with `events` while the second holds its request, and
    /// cancels the fetch's task: what the task gives back.
    static func cancelledFetch(
        on pool: RelayPool,
        sockets: [ScriptedSocket],
        answeringWith events: [Event]
    ) async throws -> Result<FetchPage, any Error> {
        let fetching = Task { try await pool.fetch([Filter(kinds: [.textNote])], pageSize: 5) }
        try await answer(sockets[0], with: events)
        guard case .request = try await sockets[1].nextClientMessage() else {
            Issue.record("The pool sent the second relay no request")
            return await fetching.result
        }
        fetching.cancel()
        return await fetching.result
    }

    /// A relay on a scripted server, as a pool test plays it: its URL, the store it answers from, and how.
    struct ScriptedRelay: Sendable {
        let url: URL
        let store: InMemoryRelay
        var answering = Answering.asStored
    }

    /// Every page of a fetch of `filters` from a pool of `relays`, each answering as it says from its store.
    static func pages(
        of filters: [Filter],
        pageSize: Int,
        from relays: [ScriptedRelay]
    ) async throws -> [FetchPage] {
        let (pool, sockets) = try await openPool(relays.map(\.url))
        return try await withThrowingTaskGroup(of: Void.self) { group in
            for (socket, relay) in zip(sockets, relays) {
                group.addTask { await Self.serve(socket, from: relay.store, relay.answering) }
            }
            defer { group.cancelAll() }
            return try await Self.pages(of: filters, from: pool, pageSize: pageSize)
        }
    }

    @Test func aPoolAsksForAPageUpToItsCursorsSecondWithRoomForWhatItReturnedThere() async throws {
        let notes = try [1, 2, 2, 3].enumerated().map { try Self.note("note \($0.offset)", secondsAgo: $0.element) }
        let ordered = Self.inStoredOrder(notes)
        let (pool, sockets) = try await Self.openPool()
        let socket = sockets[0]
        let filters = [Filter(kinds: [.textNote], limit: 50)]

        async let first = pool.fetch(filters, pageSize: 2)
        guard case .request(let firstID, let asked) = try await socket.nextClientMessage() else {
            Issue.record("The pool sent no request")
            return
        }
        #expect(asked == [Filter(kinds: [.textNote], limit: 2)])
        for event in ordered.prefix(2) {
            socket.deliver(.event(subscriptionID: firstID, event))
        }
        socket.deliver(.endOfStoredEvents(subscriptionID: firstID))
        let firstPage = try await first
        #expect(try await socket.nextClientMessage() == .close(subscriptionID: firstID))

        async let second = pool.fetch(filters, pageSize: 2, after: firstPage.next)
        guard case .request(let secondID, let askedAgain) = try await socket.nextClientMessage() else {
            Issue.record("The pool sent no second request")
            return
        }
        #expect(askedAgain == [Filter(kinds: [.textNote], until: fixedNow.addingTimeInterval(-2), limit: 3)])
        for event in ordered.dropFirst() {
            socket.deliver(.event(subscriptionID: secondID, event))
        }
        socket.deliver(.endOfStoredEvents(subscriptionID: secondID))
        let secondPage = try await second

        #expect(firstPage.events == Array(ordered.prefix(2)))
        #expect(secondPage.events == Array(ordered.suffix(2)))
    }

    @Test func aPoolGivesEachEventOnceWhicheverOfItsRelaysHoldIt() async throws {
        let notes = try (0..<12).map { try Self.note("note \($0)", secondsAgo: $0 / 3) }
        let first = await Self.relay(holding: Array(notes.prefix(8)))
        let second = await Self.relay(holding: Array(notes.suffix(7)))

        let pages = try await Self.pages(
            of: [Filter(kinds: [.textNote])],
            pageSize: 3,
            from: [ScriptedRelay(url: relayURL, store: first), ScriptedRelay(url: otherRelayURL, store: second)]
        )

        #expect(pages.allSatisfy { $0.events.count <= 3 })
        #expect(pages.flatMap(\.events) == Self.inStoredOrder(notes))
    }

    @Test func aRelayThatSendsMoreThanTheLimitStillPagesEachEventOnce() async throws {
        let notes = try (0..<600).map { try Self.note("note \($0)", secondsAgo: $0 / 3) }
        let store = await Self.relay(holding: notes, maximumLimit: 1_000)

        let pages = try await Self.pages(
            of: [Filter(kinds: [.textNote])],
            pageSize: 200,
            from: [ScriptedRelay(url: relayURL, store: store, answering: .ignoringLimits)]
        )

        #expect(pages.allSatisfy { $0.events.count <= 200 })
        #expect(pages.flatMap(\.events) == Self.inStoredOrder(notes))
    }

    @Test func aRelayThatClosesTheRequestIsLeftOut() async throws {
        let notes = try (1...4).map { try Self.note("note \($0)", secondsAgo: $0) }
        let open = await Self.relay(holding: Array(notes.prefix(2)))
        let closing = await Self.relay(holding: notes)

        let pages = try await Self.pages(
            of: [Filter()],
            pageSize: 5,
            from: [
                ScriptedRelay(url: relayURL, store: open),
                ScriptedRelay(url: otherRelayURL, store: closing, answering: .closing)
            ]
        )

        #expect(pages.flatMap(\.events) == Array(notes.prefix(2)))
        await #expect(throws: NostrError.noRelayAnswered) {
            try await Self.pages(
                of: [Filter()],
                pageSize: 5,
                from: [ScriptedRelay(url: relayURL, store: closing, answering: .closing)]
            )
        }
    }

    @Test func aCancelledFetchGivesNoPageFromTheRelaysThatAnsweredBeforeIt() async throws {
        let notes = try (1...3).map { try Self.note("note \($0)", secondsAgo: $0) }
        let (pool, sockets) = try await Self.openPool([relayURL, otherRelayURL])

        let result = try await Self.cancelledFetch(on: pool, sockets: sockets, answeringWith: notes)

        #expect(throws: NostrError.cancelled) { try result.get() }
    }

    @Test func aPoolWithNoConnectedRelayToReadAnswersNoFetch() async throws {
        let (pool, _) = try await Self.openPool()
        let elsewhere = try #require(URL(string: "wss://relay.example.net"))

        await #expect(throws: NostrError.noRelayAnswered) { try await pool.fetch([Filter()], on: [elsewhere]) }
        await pool.stop()
        await #expect(throws: NostrError.noRelayAnswered) { try await pool.fetch([Filter()]) }
    }

    @Test func aPoolSplitsAFilterToWhatTheRelayTakes() async throws {
        let authors = Set((0..<120).map { PrivateKey(testSeed: "fetched author \($0)").publicKey })
        let (pool, sockets) = try await Self.openPool()

        async let page = pool.fetch([Filter(authors: authors)], pageSize: 10)
        guard case .request(let id, let asked) = try await sockets[0].nextClientMessage() else {
            Issue.record("The pool sent no request")
            return
        }
        sockets[0].deliver(.endOfStoredEvents(subscriptionID: id))
        let fetched = try await page

        #expect(fetched == FetchPage(events: [], next: nil))
        #expect(asked.count == 3)
        #expect(asked.allSatisfy { ($0.authors?.count ?? 0) <= 50 && $0.limit == 10 })
        #expect(asked.reduce(into: Set<PublicKey>()) { $0.formUnion($1.authors ?? []) } == authors)
    }

    @Test func aPoolRefusesACursorFromAFetchOfOtherEvents() async throws {
        let relay = await Self.relay(holding: try (1...3).map { try Self.note("note \($0)", secondsAgo: $0) })
        let cursor = try await relay.fetch([Filter(kinds: [.textNote])], pageSize: 1).next
        let (pool, _) = try await Self.openPool()

        await #expect(throws: NostrError.invalidCursor) {
            try await pool.fetch([Filter(kinds: [.reaction])], after: cursor)
        }
    }
}
