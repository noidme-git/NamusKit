import Foundation
import NamusKitCore
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// What a relay logs as it paces its events, with counts and times only: how long it holds every write after a refusal
/// as too many, and the write buckets it keeps to; and what its write budget logs beside it, under NamusKitAPI's
/// category, with counts and priorities only.
extension LogCoverageTests {
    @Test func aRelayLogsHowLongItHoldsEveryWriteAfterARefusalAsTooMany() async throws {
        let harness = RelayHarness(pacing: Relay.Pacing(), log: log)
        let socket = try await harness.open()
        let limited = try makeEvent("alice's first words")
        let publishing = Task { await harness.relay.publish(limited, priority: .high) }
        _ = try await socket.nextClientMessage()
        let reason = RelayReason("rate-limited: alice writes too fast [rate.alice retry=3]")
        socket.deliver(.eventResult(eventID: limited.id, isAccepted: false, reason: reason))
        _ = await publishing.value

        expectEntry(
            .notice,
            "nostr.relay",
            "Holding every write to \(token(relayURL)) for 3.0 seconds: it refused one as too many"
        )
        expectEntry(.debug, "api.write-budget", "Let a high write go: 29 left")
        expectEntry(.notice, "api.write-budget", "Emptied the budget, and holding every write for 3.0 seconds")
        expectNothingPersonal(revealing: [limited])
    }

    @Test func aRelayLogsTheWriteBucketsItKeepsToWithTheirNumbersOnly() async throws {
        let harness = RelayHarness(pacing: Relay.Pacing(), log: log)
        var limits = RelayLimits.conservative
        limits.writesPerKey = RelayLimits.WriteBucket(burst: 20, refillPerSecond: 0.2)

        await harness.relay.paceWrites(within: limits)
        await harness.relay.paceWrites(within: limits)
        await harness.relay.paceWrites(within: .conservative)

        let relay = token(relayURL)
        expectEntry(
            .notice,
            "nostr.relay",
            "Pacing writes to \(relay) as its published write buckets ask: 20 at once, then 0.2 a second"
        )
        expectEntry(.notice, "nostr.relay", "Pacing writes to \(relay) as the app asks: 30 at once, then 1.5 a second")
        #expect(entries(saying: "Pacing writes to").count == 2)
        expectNothingPersonal()
    }
}
