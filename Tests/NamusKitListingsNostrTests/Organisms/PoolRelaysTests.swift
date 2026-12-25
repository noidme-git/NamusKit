import Foundation
import NamusKitCore
import NamusKitListings
@testable import NamusKitListingsNostr
import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// A relay pool as the service reads through it, against a relay a scripted server plays: the relay's closing of a read
/// as the kit's error, no more events than the filters ask for, and nothing when the relay has nothing.
@Suite(.timeLimit(.minutes(1)))
struct PoolRelaysTests {
    static let url = URL(string: "wss://relay.example.com")!

    let server = ScriptedServer()
    let clock = ManualClock()
    let relay: Relay
    let pool: RelayPool

    init() {
        relay = Relay(
            url: Self.url, connector: server, networkMonitor: nil,
            configuration: Relay.Configuration(connection: WebSocketConnection.Configuration(pingInterval: nil)),
            clock: clock, now: { Samples.now }
        )
        pool = RelayPool(relays: [relay], clock: clock, now: { Samples.now })
    }

    /// Starts the pool, and gives the relay's socket once the relay is open.
    func open() async throws -> ScriptedSocket {
        await pool.start()
        let socket = try await server.nextSocket()
        socket.accept()
        for await state in relay.stateUpdates() where state == .open {
            break
        }
        return socket
    }

    /// Reads the events that match `filters` through the pool, and gives the read under way and the ID of the
    /// subscription the relay was asked for.
    func read(
        _ filters: [Filter],
        on socket: ScriptedSocket
    ) async throws -> (Task<[Event], any Error>, String) {
        let relays = PoolRelays(pool: pool)
        let reading = Task { try await relays.events(matching: filters, on: [Self.url]) }
        guard case .text(let sent) = try await socket.nextSentMessage(),
              case .request(let id, _) = try ClientMessage(parsing: sent) else {
            reading.cancel()
            throw UnexpectedRequest()
        }
        return (reading, id)
    }

    /// A listing event the seller signed, made with the change `write`.
    static func listing(_ write: String) throws -> Event {
        try UnsignedEvent(
            author: Samples.seller.publicKey, kind: 30402, tags: [Event.Tag("d", [write])], createdAt: Samples.now
        ).signed(with: Samples.seller)
    }

    @Test(arguments: [
        ("auth-required: who are you", ListingsError.unauthorized),
        ("rate-limited: slow down", .rateLimited(retryAfter: nil)),
        ("restricted: members only", .notAllowed),
        ("blocked: not here", .notAllowed),
        ("error: storage failed", .serverUnavailable)
    ])
    func aReadTheRelayClosesWithoutAnEventIsItsReasonsError(reason: String, error: ListingsError) async throws {
        let socket = try await open()
        let (reading, id) = try await read([Filter(kinds: [30402])], on: socket)

        socket.deliver(.text(RelayMessage.closed(subscriptionID: id, reason: RelayReason(reason)).encoded()))

        await #expect(throws: error) {
            try await reading.value
        }
        await pool.stop()
    }

    @Test func aRelayThatSendsMoreThanTheFiltersAskForGivesOnlyAsManyAsTheyAskFor() async throws {
        let socket = try await open()
        let (reading, id) = try await read([Filter(kinds: [30402], limit: 2)], on: socket)

        for write in ["write-1", "write-2", "write-3"] {
            socket.deliver(.text(RelayMessage.event(subscriptionID: id, try Self.listing(write)).encoded()))
        }

        #expect(try await reading.value.count == 2)
        await pool.stop()
    }

    @Test func aRelayWithNothingToSendGivesNothing() async throws {
        let socket = try await open()
        let (reading, id) = try await read([Filter(kinds: [30402])], on: socket)

        socket.deliver(.text(RelayMessage.endOfStoredEvents(subscriptionID: id).encoded()))

        #expect(try await reading.value.isEmpty)
        await pool.stop()
    }
}

/// The relay was sent something other than a subscription.
private struct UnexpectedRequest: Error {}
