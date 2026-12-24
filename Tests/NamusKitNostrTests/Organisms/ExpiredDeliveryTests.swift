import Foundation
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// What a relay delivers of events that expire (NIP-40), judged at the date the relay's `now` gives as each comes: by
/// default, none that has expired by then; with ``Relay/Configuration/dropsExpiredEvents`` off, as for an archive,
/// every one.
@Suite(.timeLimit(.minutes(1)))
struct ExpiredDeliveryTests {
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
}
