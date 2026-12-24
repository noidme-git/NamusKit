import Foundation
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// What a relay delivers of events that expire (NIP-40), judged at the date the relay's `now` gives as each comes: by
/// default, none that has expired by then; with ``Relay/Configuration/dropsExpiredEvents`` off, as for an archive,
/// every one. A pool's paged fetch pages by what the relays sent, expired events included, and leaves those out of
/// its pages as the relays' subscriptions would.
@Suite(.timeLimit(.minutes(1)))
struct ExpiredDeliveryTests {
    /// A note dated `seconds` before ``fixedNow``, expired `expiredSecondsAgo` before it when that's given.
    static func note(_ content: String, secondsAgo seconds: Int, expiredSecondsAgo expiry: Int? = nil) throws -> Event {
        let tags = expiry.map { [Event.Tag.expiration(fixedNow.addingTimeInterval(-Double($0)))] } ?? []
        return try makeEvent(content, tags: tags, at: fixedNow.addingTimeInterval(-Double(seconds)))
    }

    /// A relay on a scripted server, its date that of its manual clock.
    struct DatedRelay {
        let server = ScriptedServer()
        let clock = ManualClock()
        let relay: Relay

        init(configuration: Relay.Configuration = .testing) {
            let clock = clock
            relay = Relay(
                url: relayURL,
                connector: server,
                networkMonitor: nil,
                configuration: configuration,
                clock: clock,
                now: { clock.date }
            )
        }

        /// Starts the relay, subscribes it to every event, and returns its open socket with the subscription's updates.
        func subscribe() async throws -> (ScriptedSocket, Subscription) {
            await relay.start()
            let socket = try await server.nextSocket()
            socket.accept()
            await relay.waitUntil { $0 == .open }
            let subscription = try await relay.subscribe(to: [Filter()], id: "all")
            _ = try await socket.nextClientMessage()
            return (socket, subscription)
        }
    }

    @Test func anEventThatHasExpiredWhenItComesIsDropped() async throws {
        let harness = DatedRelay()
        let (socket, subscription) = try await harness.subscribe()
        let soon = harness.clock.date.addingTimeInterval(60)
        let fresh = try makeEvent("for a minute", tags: [.expiration(soon)])
        let lasting = try makeEvent("for good")

        socket.deliver(.event(subscriptionID: "all", fresh))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .event(fresh, relay: relayURL))

        harness.clock.advance(by: .seconds(60))
        let stale = try makeEvent("for a minute too", tags: [.expiration(soon)])
        socket.deliver(.event(subscriptionID: "all", stale))
        socket.deliver(.event(subscriptionID: "all", lasting))
        #expect(await updates.next() == .event(lasting, relay: relayURL))
    }

    @Test func anArchiveIsDeliveredExpiredEventsToo() async throws {
        let harness = DatedRelay(configuration: Relay.Configuration(
            connection: WebSocketConnection.Configuration(pingInterval: nil),
            dropsExpiredEvents: false
        ))
        let (socket, subscription) = try await harness.subscribe()
        let anHourAgo = harness.clock.date.addingTimeInterval(-3_600)
        let expired = try makeEvent("gone an hour ago", tags: [.expiration(anHourAgo)])

        socket.deliver(.event(subscriptionID: "all", expired))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .event(expired, relay: relayURL))
    }

    @Test func anExpirationThatIsntATimeNeverExpires() async throws {
        let harness = DatedRelay()
        let (socket, subscription) = try await harness.subscribe()
        let unreadable = try makeEvent("no date", tags: [Event.Tag("expiration", ["soon"])])

        harness.clock.advance(by: .seconds(86_400))
        socket.deliver(.event(subscriptionID: "all", unreadable))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .event(unreadable, relay: relayURL))
    }

    @Test func dropsExpiredEventsByDefault() {
        #expect(Relay.Configuration().dropsExpiredEvents)
    }

    // MARK: Paged fetches

    @Test func aPagedFetchLeavesAnExpiredEventOutButReadsOnPastIt() async throws {
        let harness = PlanHarness([relayURL])
        let socket = try await harness.open()[0]
        let newest = try Self.note("newest", secondsAgo: 10)
        let expired = try Self.note("gone five seconds ago", secondsAgo: 20, expiredSecondsAgo: 5)
        let older = try (1...2).map { try Self.note("older \($0)", secondsAgo: 20 + 10 * $0) }
        let notes = [Filter(kinds: [.textNote])]

        // The relay holds four notes, and sends the newest two, as many as the page asks.
        let first = Task { try await harness.pool.fetch(notes, pageSize: 2) }
        try await FetchTests.answer(socket, with: [newest, expired])
        let page = try await first.value

        #expect(page.events == [newest])
        let next = try #require(page.next)
        let second = Task { try await harness.pool.fetch(notes, pageSize: 2, after: next) }
        try await FetchTests.answer(socket, with: [expired] + older)
        #expect(try await second.value.events == older)
    }

    @Test func aPagedFetchFromAnArchiveKeepsTheExpiredEvents() async throws {
        let harness = RelayHarness(configuration: Relay.Configuration(
            connection: WebSocketConnection.Configuration(pingInterval: nil),
            dropsExpiredEvents: false
        ))
        let pool = RelayPool(relays: [harness.relay], clock: ManualClock(), now: { fixedNow })
        await pool.start()
        let socket = try await harness.server.nextSocket()
        socket.accept()
        await harness.relay.waitUntil { $0 == .open }
        let newest = try Self.note("newest", secondsAgo: 10)
        let expired = try Self.note("gone five seconds ago", secondsAgo: 20, expiredSecondsAgo: 5)

        let fetching = Task { try await pool.fetch([Filter(kinds: [.textNote])], pageSize: 2) }
        try await FetchTests.answer(socket, with: [newest, expired])

        #expect(try await fetching.value.events == [newest, expired])
    }
}
