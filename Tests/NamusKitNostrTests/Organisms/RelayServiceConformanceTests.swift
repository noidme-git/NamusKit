import Foundation
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// A ``RelayPool`` used through the ``RelayService`` seam, as a reader or a writer that takes any relay service uses
/// it: each relay on a scripted server, so the test plays the relay.
@Suite(.timeLimit(.minutes(1)))
struct RelayServiceConformanceTests {
    /// Two relays on scripted servers, in one pool, which the tests reach only through the seam.
    private struct Pooled {
        let first = RelayHarness(url: relayURL)
        let second = RelayHarness(url: otherRelayURL)
        let pool: RelayPool

        init() {
            pool = RelayPool(relays: [first.relay, second.relay], clock: ManualClock(), now: { fixedNow })
        }

        var service: some RelayService { pool }
    }

    @Test func theRelaysConnectedAreThoseOpenNow() async throws {
        let pooled = Pooled()
        #expect(await pooled.service.connectedRelays() == [])

        await pooled.pool.start()
        let first = try await pooled.first.server.nextSocket()
        _ = try await pooled.second.server.nextSocket()
        first.accept()
        await pooled.first.relay.waitUntil { $0 == .open }
        #expect(await pooled.service.connectedRelays() == [relayURL])

        first.fail(with: .connectionFailed(.networkConnectionLost))
        await pooled.first.relay.waitUntil { state in
            if case .waitingToRetry = state { true } else { false }
        }
        #expect(await pooled.service.connectedRelays() == [])

        await pooled.pool.stop()
        #expect(await pooled.service.connectedRelays() == [])
    }

    @Test func aPublishThroughTheSeamGivesThePlansVerdict() async throws {
        let harness = RelayHarness()
        let pool = RelayPool(relays: [harness.relay], clock: ManualClock(), now: { fixedNow })
        let service: any RelayService = pool
        await pool.start()
        let socket = try await harness.server.nextSocket()
        socket.accept()
        await harness.relay.waitUntil { $0 == .open }
        let event = try makeEvent()

        let publishing = Task { await service.publish(event, plan: PublishPlan()) }
        #expect(try await socket.nextClientMessage() == .event(event))
        socket.deliver(.eventResult(eventID: event.id, isAccepted: true, reason: RelayReason("duplicate: have it")))

        let result = await publishing.value
        #expect(result.eventID == event.id)
        #expect(result.outcomes == [relayURL: .accepted(RelayReason("duplicate: have it"))])
        #expect(result.verdict == .accepted)
    }

    @Test func aSubscriptionThroughTheSeamDeliversUntilItsClosed() async throws {
        let harness = RelayHarness()
        let pool = RelayPool(relays: [harness.relay], clock: ManualClock(), now: { fixedNow })
        let service: any RelayService = pool
        await pool.start()
        let socket = try await harness.server.nextSocket()
        socket.accept()
        await harness.relay.waitUntil { $0 == .open }
        let filter = Filter(kinds: [.textNote])

        let subscription = try await service.subscribe(to: [filter], on: [relayURL], id: "notes", resume: nil)
        #expect(try await socket.nextClientMessage() == .request(subscriptionID: "notes", filters: [filter]))
        var updates = subscription.makeAsyncIterator()
        let note = try makeEvent()
        socket.deliver(.event(subscriptionID: "notes", note))
        #expect(await updates.next() == .event(note, relay: relayURL))

        await service.unsubscribe(subscription)
        #expect(try await socket.nextClientMessage() == .close(subscriptionID: "notes"))
        #expect(await updates.next() == nil)
    }

    @Test func aSubscriptionThroughTheSeamRefusesAnUnusableID() async {
        let service: any RelayService = RelayPool(clock: ManualClock())
        await #expect(throws: NostrError.invalidSubscriptionID) {
            try await service.subscribe(to: [Filter()], on: nil, id: "", resume: nil)
        }
    }
}
