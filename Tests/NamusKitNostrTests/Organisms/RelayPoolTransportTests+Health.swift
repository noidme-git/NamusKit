import Foundation
import NamusKitNostr
import NamusKitRealtime
import NamusKitSync
import NamusKitTesting
import Testing

/// What a relay transport tells the outbox when the pool's health keeps an item's event from a relay its plan needs:
/// that item is left for later, never the whole transport, as a wait the relay asked for would.
extension RelayPoolTransportTests {
    /// A note to send whose words are `words`.
    static func note(_ id: String, _ words: String) -> Outbox.Item {
        Outbox.Item(id: id, destination: "everyone", payload: Data(words.utf8))
    }

    @Test func aNeededRelayWhoseWritesArePausedLeavesOnlyTheItemForLater() async throws {
        let own = RelayHarness(url: relayURL)
        let mirror = RelayHarness(url: otherRelayURL)
        let pool = RelayPool(relays: [own.relay, mirror.relay], clock: ManualClock(), now: { fixedNow })
        let transport = transport(over: pool, plan: PublishPlan(acceptance: .these([relayURL, otherRelayURL])))
        await pool.start()
        var sockets: [ScriptedSocket] = []
        for harness in [own, mirror] {
            let socket = try await harness.server.nextSocket()
            socket.accept()
            await harness.relay.waitUntil { $0 == .open }
            sockets.append(socket)
        }
        let blocking = Task { await transport.send(Self.note("note-1", "Hello")) }
        for (socket, answer) in zip(sockets, ["", "blocked: not here"]) {
            guard case .event(let event) = try await socket.nextClientMessage() else { throw NotAnEvent() }
            socket.deliver(.eventResult(eventID: event.id, isAccepted: answer.isEmpty, reason: RelayReason(answer)))
        }
        #expect(await blocking.value == .refused)

        #expect(await transport.send(Self.note("note-2", "Hello again")) == .unavailable)
    }
}

/// A test's expectation that a relay was sent an event, unmet.
private struct NotAnEvent: Error {}
