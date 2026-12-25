import Foundation
import NamusKitCore
import NamusKitNostr
import NamusKitPlaces
import NamusKitPlacesNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// Area posts on the pool an app gets by default, which keeps its relays' health under the standard policy: a post or
/// a withdrawal the pool holds back while it pauses writes to the app's relay, as after the relay asked it to slow
/// down, is rate-limited until the pause ends, not unavailable.
@Suite(.timeLimit(.minutes(1)))
struct NostrAreaPostServicePauseTests {
    let harness = ServiceHarness()
    let server = ScriptedServer()
    let relay: Relay
    let pool: RelayPool

    init() {
        let clock = harness.clock
        relay = Relay(
            url: ServiceSample.relayURL, connector: server, networkMonitor: nil,
            configuration: Relay.Configuration(connection: WebSocketConnection.Configuration(pingInterval: nil)),
            clock: clock, now: { clock.date }
        )
        pool = RelayPool(relays: [relay], health: RelayHealthPolicy(), clock: clock, now: { clock.date })
    }

    /// The app's relay's socket, once the pool has it open.
    func open() async throws -> ScriptedSocket {
        await pool.start()
        let socket = try await server.nextSocket()
        socket.accept()
        for await state in relay.stateUpdates() where state == .open {
            break
        }
        return socket
    }

    @Test("A post and a withdrawal the pool holds back while it pauses writes to the app's relay wait for the pause")
    func writesDuringAPauseWaitForIt() async throws {
        let socket = try await open()
        let service = harness.service(over: pool)
        let posting = Task { try await service.publish(ServiceSample.draft(), key: ServiceSample.writeKey("first")) }
        let first = try await Self.nextEvent(on: socket)
        let slowDown = RelayMessage.eventResult(
            eventID: first.id, isAccepted: false, reason: RelayReason("rate-limited: slow down")
        )
        socket.deliver(.text(slowDown.encoded()))
        await #expect(throws: AreaPostError.rateLimited(retryAfter: nil)) { try await posting.value }

        await #expect(throws: AreaPostError.rateLimited(retryAfter: .seconds(60))) {
            try await service.publish(ServiceSample.draft("Lost: a red scarf"), key: ServiceSample.writeKey("second"))
        }
        let firstPost = try #require(AreaPost<Notice>.ID(rawValue: first.id.hexEncodedString()))
        await #expect(throws: AreaPostError.rateLimited(retryAfter: .seconds(60))) {
            try await service.withdraw([.post(firstPost)], key: ServiceSample.writeKey("withdraw"))
        }

        #expect(Self.eventCount(on: socket) == 1)
        await pool.stop()
    }

    /// The next event the relay is sent on `socket`, past any other message.
    static func nextEvent(on socket: ScriptedSocket) async throws -> Event {
        while true {
            guard case .text(let text) = try await socket.nextSentMessage() else { continue }
            if case .event(let event) = try ClientMessage(parsing: text) {
                return event
            }
        }
    }

    /// How many events the relay was sent on `socket`.
    static func eventCount(on socket: ScriptedSocket) -> Int {
        socket.sentMessages.count { message in
            guard case .text(let text) = message, case .event? = try? ClientMessage(parsing: text) else { return false }
            return true
        }
    }
}
