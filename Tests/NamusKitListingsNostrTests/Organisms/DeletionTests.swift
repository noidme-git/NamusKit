import Foundation
import NamusKitCore
import NamusKitListings
@testable import NamusKitListingsNostr
import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// Where a listing goes and how it leaves, on the app's relay and a public mirror: each version to both, a sale
/// published as sold to both, and a deletion (NIP-09) to every relay each version went to, after the sold version, even
/// once the app has dropped the mirror and started again, the delete sent again while a mirror may take it later; a
/// relay the pool has none for reached through one the app makes.
@Suite(.timeLimit(.minutes(1)))
struct DeletionTests {
    let market: Marketplace

    init() throws {
        market = try Marketplace()
    }

    /// The kinds of the events `relay` was sent, in order.
    func kinds(sentTo relay: InMemoryRelay) async -> [Event.Kind] {
        await relay.receivedEvents.map(\.kind)
    }

    @Test func aListingGoesToTheAppsRelayAndTheMirrors() async throws {
        let listing = try await market.service().create(in: Samples.bicycles, Samples.content(), key: Samples.write)

        for relay in [market.app, market.mirror] {
            let stored = await relay.storedEvents
            #expect(stored.compactMap(\.address?.tagValue) == [listing.id.rawValue])
        }
    }

    @Test func aDeletionGoesToEveryRelayEachVersionWentToAfterTheSoldVersion() async throws {
        let id = try await market.service().create(in: Samples.bicycles, Samples.content(), key: Samples.write).id
        market.advance(by: 60)
        let sale = Listing.Closing(outcome: .completed, closedDate: market.clock.date)
        let sold = try await market.service().apply(.close, to: id, closing: sale, key: .sample("move-1"))
        market.advance(by: 60)

        // The app drops the mirror, and starts again with the same store.
        try await market.service(mirrors: []).delete(id, key: .sample("delete-1"))

        #expect(sold.state == .closed)
        for relay in [market.app, market.mirror] {
            #expect(await kinds(sentTo: relay) == [.listing, .listing, .deletion])
            let events = await relay.receivedEvents
            #expect(events[1].tags(named: "status").first?.value == "sold")
            #expect(events[2].tags.map(\.fields) == [["a", id.rawValue], ["k", "30402"]])
            #expect(events[2].createdAt > events[1].createdAt)
            #expect(await relay.storedEvents.filter { $0.kind == .listing }.isEmpty)
        }
        await #expect(throws: ListingsError.notFound) {
            try await market.service().listing(id)
        }
    }

    @Test func aMirrorThatRefusedTheListingIsntSentItsDeletion() async throws {
        await market.mirror.setPolicy { event in event.kind == .listing ? RelayReason("blocked: not here") : nil }
        let id = try await market.service().create(in: Samples.bicycles, Samples.content(), key: Samples.write).id
        market.advance(by: 60)

        try await market.service().delete(id, key: .sample("delete-1"))

        #expect(await kinds(sentTo: market.app) == [.listing, .deletion])
        #expect(await kinds(sentTo: market.mirror) == [.listing])
    }

    /// A mirror that took the listing answers its deletion in a way sending it again may change: a rate limit, its own
    /// error, a want of credentials. The delete stands at the app's relay and fails as the server unavailable, which
    /// the centre's outbox sends again for that change alone, and the same delete, after a relaunch, sends the same
    /// deletion to the mirror alone.
    @Test(arguments: ["rate-limited: slow down", "error: try later", "auth-required: who are you"])
    func aMirrorThatMayTakeTheDeletionLaterFailsTheDeleteUntilItDoes(refusal: String) async throws {
        let id = try await market.service().create(in: Samples.bicycles, Samples.content(), key: Samples.write).id
        market.advance(by: 60)
        await market.mirror.setPolicy { event in event.kind == .deletion ? RelayReason(refusal) : nil }

        await #expect(throws: ListingsError.serverUnavailable) {
            try await market.service().delete(id, key: .sample("delete-1"))
        }
        #expect(await market.mirror.storedEvents.map(\.kind) == [.listing])

        await market.mirror.setPolicy { _ in nil }
        market.advance(by: 60)
        try await market.service().delete(id, key: .sample("delete-1"))

        #expect(await kinds(sentTo: market.app) == [.listing, .deletion])
        #expect(await kinds(sentTo: market.mirror) == [.listing, .deletion, .deletion])
        let deletion = try #require(await market.app.receivedEvents.last)
        #expect(await market.mirror.receivedEvents.last?.id == deletion.id, "The mirror gets the same deletion")
        #expect(await market.mirror.storedEvents.filter { $0.kind == .listing }.isEmpty)
    }

    @Test func theAppsRelaysRefusalOfTheDeletionIsTheKitsError() async throws {
        let id = try await market.service().create(in: Samples.bicycles, Samples.content(), key: Samples.write).id
        await market.app.setPolicy { event in event.kind == .deletion ? RelayReason("blocked: no deletions") : nil }

        await #expect(throws: ListingsError.notAllowed) {
            try await market.service().delete(id, key: .sample("delete-1"))
        }
    }

    // MARK: A relay the pool has none for

    @Test func thePoolReachesARelayItHasNoneForThroughOneTheAppMakes() async throws {
        let server = ScriptedServer()
        let clock = ManualClock(startDate: Samples.now)
        let dropped = URL(string: "wss://dropped.example.org")!
        let made = Relay(
            url: dropped, connector: server, networkMonitor: nil,
            configuration: Relay.Configuration(connection: WebSocketConnection.Configuration(pingInterval: nil)),
            clock: clock, now: { Samples.now }
        )
        let relays = RelayPool(makeRelay: { _ in made })
        let deletion = try UnsignedEvent.deletion(
            addresses: [try #require(Event.Address(tagValue: Samples.listingID.rawValue))],
            by: Samples.seller.publicKey, createdAt: Samples.now
        ).signed(with: Samples.seller)

        async let result = relays.publish(deletion, plan: PublishPlan(relays: [dropped]))
        let socket = try await server.nextSocket()
        socket.accept()
        guard case .text(let sent) = try await socket.nextSentMessage(),
              case .event(let event) = try ClientMessage(parsing: sent) else {
            Issue.record("The relay sent something other than the event")
            return
        }
        socket.deliver(.text(RelayMessage.eventResult(eventID: event.id, isAccepted: true, reason: RelayReason(""))
            .encoded()))

        #expect(await result.outcomes == [dropped: .accepted(RelayReason(""))])
        #expect(event.id == deletion.id)
        #expect(await RelayPool().publish(deletion, plan: PublishPlan(relays: [dropped])).outcomes.isEmpty)
    }
}
