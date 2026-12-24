import Foundation
import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// Which items a relay transport can carry: those with a relay their plan needs that's connected, or connecting and
/// so taking events once its socket opens, and that isn't resting.
extension RelayPoolTransportTests {
    /// A pool of the harness's relay, on the harness's clock.
    func pool(of harness: RelayHarness) -> RelayPool {
        RelayPool(relays: [harness.relay], clock: harness.clock, now: { fixedNow })
    }

    /// Starts `pool`, and returns once its relay's socket is asked for and not yet open.
    func startConnecting(_ pool: RelayPool, on harness: RelayHarness) async throws {
        await pool.start()
        _ = try await harness.server.nextSocket()
        await harness.relay.waitUntil { $0 == .connecting }
    }

    @Test func aRelayStillConnectingCanCarryAnItem() async throws {
        let harness = RelayHarness()
        let pool = pool(of: harness)
        let transport = transport(over: pool)
        #expect(await transport.canCarry(Self.item) == false)

        try await startConnecting(pool, on: harness)

        #expect(await transport.canCarry(Self.item))
    }

    @Test func aRelayWaitingToTryAgainCantCarryAnItem() async throws {
        let harness = RelayHarness()
        let pool = pool(of: harness)
        let transport = transport(over: pool)
        await pool.start()

        try await harness.server.nextSocket().fail(with: .connectionFailed(.networkConnectionLost))
        await harness.relay.waitUntil { state in
            if case .waitingToRetry = state { true } else { false }
        }

        #expect(await transport.canCarry(Self.item) == false)
    }

    @Test func onlyARequiredRelayConnectingCanCarryAnItem() async throws {
        let harness = RelayHarness()
        let pool = pool(of: harness)
        try await startConnecting(pool, on: harness)

        let elsewhere = transport(over: pool, plan: PublishPlan(acceptance: .these([otherRelayURL])))
        let here = transport(over: pool, plan: PublishPlan(acceptance: .these([relayURL, otherRelayURL])))

        #expect(await elsewhere.canCarry(Self.item) == false)
        #expect(await here.canCarry(Self.item))
    }

    @Test func aRelayThatRestsCantCarryAnItemWhileItConnects() async throws {
        let harness = RelayHarness()
        let health = RelayHealth(clock: ManualClock(), now: { fixedNow })
        let pool = RelayPool(relays: [harness.relay], health: health, clock: harness.clock, now: { fixedNow })
        let transport = transport(over: pool, plan: PublishPlan(acceptance: .these([relayURL])))
        await pool.start()
        for _ in 1...3 {
            try await harness.server.nextSocket().fail(with: .connectionFailed(.cannotConnectToHost))
            await harness.relay.waitUntil { state in
                if case .waitingToRetry = state { true } else { false }
            }
            await waitUntil { harness.clock.sleeperCount > 0 }
            harness.clock.advance(by: .seconds(60))
        }
        _ = try await harness.server.nextSocket()
        await harness.relay.waitUntil { $0 == .connecting }
        await waitUntil { await health.state(of: relayURL).restingUntil != nil }

        #expect(await transport.canCarry(Self.item) == false)
    }
}
