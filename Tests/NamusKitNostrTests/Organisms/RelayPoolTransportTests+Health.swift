import Foundation
import NamusKitNostr
import NamusKitRealtime
import NamusKitSync
import NamusKitTesting
import Testing

/// What a relay transport tells the outbox when the pool's health keeps an item's event from a relay its plan needs:
/// that item is left for later, never the whole transport, as a wait the relay asked for would; and a wait a relay
/// asks for is that wait, whatever the pool's pause on another relay.
extension RelayPoolTransportTests {
    /// A note to send whose words are `words`.
    static func note(_ id: String, _ words: String) -> Outbox.Item {
        Outbox.Item(id: id, destination: "everyone", payload: Data(words.utf8))
    }

    /// The sockets of `harnesses`' relays, once the pool has each open.
    func open(_ harnesses: [RelayHarness]) async throws -> [ScriptedSocket] {
        var sockets: [ScriptedSocket] = []
        for harness in harnesses {
            let socket = try await harness.server.nextSocket()
            socket.accept()
            await harness.relay.waitUntil { $0 == .open }
            sockets.append(socket)
        }
        return sockets
    }

    @Test func aNeededRelayWhoseWritesArePausedLeavesOnlyTheItemForLater() async throws {
        let own = RelayHarness(url: relayURL)
        let mirror = RelayHarness(url: otherRelayURL)
        let pool = RelayPool(relays: [own.relay, mirror.relay], clock: ManualClock(), now: { fixedNow })
        let transport = transport(over: pool, plan: PublishPlan(acceptance: .these([relayURL, otherRelayURL])))
        await pool.start()
        let sockets = try await open([own, mirror])
        let blocking = Task { await transport.send(Self.note("note-1", "Hello")) }
        for (socket, answer) in zip(sockets, ["", "blocked: not here"]) {
            guard case .event(let event) = try await socket.nextClientMessage() else { throw NotAnEvent() }
            socket.deliver(.eventResult(eventID: event.id, isAccepted: answer.isEmpty, reason: RelayReason(answer)))
        }
        #expect(await blocking.value == .refused)

        #expect(await transport.send(Self.note("note-2", "Hello again")) == .unavailable)
    }

    @Test func aRelaysWaitBesideARelayWhoseWritesArePausedIsTheWaitTheOutboxLeavesTheTransportFor() async throws {
        let own = RelayHarness(url: relayURL)
        let mirror = RelayHarness(url: otherRelayURL)
        let pool = RelayPool(relays: [own.relay, mirror.relay], clock: ManualClock(), now: { fixedNow })
        let transport = transport(over: pool)
        await pool.start()
        let sockets = try await open([own, mirror])
        let blocking = Task { await transport.send(Self.note("note-1", "Hello")) }
        for (socket, answer) in zip(sockets, ["", "blocked: not here"]) {
            guard case .event(let event) = try await socket.nextClientMessage() else { throw NotAnEvent() }
            socket.deliver(.eventResult(eventID: event.id, isAccepted: answer.isEmpty, reason: RelayReason(answer)))
        }
        try #require(await blocking.value == .accepted)

        // The mirror's writes are paused for 15 minutes; the app's relay asks for three seconds.
        let slowed = Task { await transport.send(Self.note("note-2", "Hello again")) }
        guard case .event(let event) = try await sockets[0].nextClientMessage() else { throw NotAnEvent() }
        let wait = RelayReason("rate-limited: slow down [writes retry=3]")
        sockets[0].deliver(.eventResult(eventID: event.id, isAccepted: false, reason: wait))

        #expect(await slowed.value == .rateLimited(retryAfter: .seconds(3)))
    }
}

/// A test's expectation that a relay was sent an event, unmet.
private struct NotAnEvent: Error {}
